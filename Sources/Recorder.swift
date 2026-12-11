import AVFoundation
import CoreMedia
import ScreenCaptureKit

/// Writes one audio track as 16 kHz mono WAV (what Whisper wants), padding gaps with
/// silence so both tracks stay aligned to the same start time.
final class TrackWriter {
    private var file: AVAudioFile?
    private let outFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private var converter: AVAudioConverter?
    private var inFormat: AVAudioFormat?
    private var framesWritten: Int64 = 0
    private let startSeconds: Double
    private let lock = NSLock()
    // Health: when audio last arrived, and when it last held any actual sound.
    private var lastBuffer: Double
    private var lastSound: Double

    init(url: URL, startSeconds: Double) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        ]
        file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        self.startSeconds = startSeconds
        lastBuffer = startSeconds
        lastSound = startSeconds
    }

    /// Seconds since audio last arrived, and since it was last not silent.
    func quietFor(now: Double) -> (noAudio: Double, silent: Double) {
        lock.lock(); defer { lock.unlock() }
        return (now - lastBuffer, now - lastSound)
    }

    private static func hasSound(_ b: AVAudioPCMBuffer) -> Bool {
        guard let samples = b.floatChannelData?[0] else { return false }
        for i in 0..<Int(b.frameLength) where abs(samples[i]) > 0.001 { return true }
        return false
    }

    func append(_ buffer: AVAudioPCMBuffer, atSeconds t: Double) {
        lock.lock(); defer { lock.unlock() }
        guard let file else { return }
        // Pad silence if this buffer starts later than where we are (gap or late start).
        let expected = Int64((t - startSeconds) * 16000)
        if expected - framesWritten > 3200 { writeSilence(expected - framesWritten, to: file) }

        if converter == nil || inFormat != buffer.format {
            inFormat = buffer.format
            converter = AVAudioConverter(from: buffer.format, to: outFormat)
        }
        guard let converter else { return }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 16000 / buffer.format.sampleRate) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if fed { inputStatus.pointee = .noDataNow; return nil }
            fed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        if status != .error, out.frameLength > 0 {
            do {
                try file.write(from: out)
                framesWritten += Int64(out.frameLength)
                lastBuffer = CallRecorder.hostSeconds() // only counts once it is on disk
                if TrackWriter.hasSound(out) { lastSound = lastBuffer }
            } catch {
                NSLog("Echo: could not write audio: \(error.localizedDescription)")
            }
        }
    }

    private func writeSilence(_ frames: Int64, to file: AVAudioFile) {
        var remaining = frames
        while remaining > 0 {
            let n = AVAudioFrameCount(min(remaining, 16000))
            guard let b = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: n) else { return }
            b.frameLength = n // zero-filled
            try? file.write(from: b)
            framesWritten += Int64(n)
            remaining -= Int64(n)
        }
    }

    func close() {
        lock.lock(); defer { lock.unlock() }
        file = nil
    }
}

/// Records two tracks at once: the Mac's sound output (the other person) and the microphone (you).
final class CallRecorder: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private let engine = AVAudioEngine()
    private var themWriter: TrackWriter?
    private var meWriter: TrackWriter?
    private let audioQueue = DispatchQueue(label: "echo.system-audio")
    private(set) var startDate = Date()
    private var streamFailed = false

    /// nil while both sides are being captured, otherwise what looks wrong.
    func problem() -> String? {
        if streamFailed { return "The other side is no longer being captured" }
        let now = CallRecorder.hostSeconds()
        guard let me = meWriter?.quietFor(now: now), let them = themWriter?.quietFor(now: now) else { return nil }
        if me.noAudio > 5 { return "Your microphone stopped recording" }
        if me.silent > 45 { return "No sound from your mic for 45s" }
        if them.silent > 45 { return "No sound from the other side for 45s" }
        return nil
    }

    static func hostSeconds() -> Double { CMTimeGetSeconds(CMClockGetTime(CMClockGetHostTimeClock())) }

    func start(themURL: URL, meURL: URL) async throws {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        guard granted else { throw EchoError("Microphone access is off. Turn it on in System Settings > Privacy & Security > Microphone.") }

        let start = CallRecorder.hostSeconds()
        startDate = Date()
        themWriter = try TrackWriter(url: themURL, startSeconds: start)
        meWriter = try TrackWriter(url: meURL, startSeconds: start)

        // Other person: everything the Mac plays (Chrome, Meet, Zoom...), minus Echo itself.
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw EchoError("No display found for audio capture.") }
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48000
        config.channelCount = 2
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: audioQueue)
        try await stream.startCapture()
        self.stream = stream

        // You: the current microphone (AirPods, headset or built-in).
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let writer = meWriter
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, when in
            let t = when.isHostTimeValid ? AVAudioTime.seconds(forHostTime: when.hostTime) : CallRecorder.hostSeconds()
            writer?.append(buffer, atSeconds: t)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() async {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        if let stream { try? await stream.stopCapture() }
        stream = nil
        themWriter?.close(); meWriter?.close()
        themWriter = nil; meWriter = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid,
              let desc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(desc) else { return }
        var asbd = asbdPtr.pointee
        guard let format = AVAudioFormat(streamDescription: &asbd) else { return }
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sampleBuffer))
        guard frames > 0, let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        pcm.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer, at: 0, frameCount: Int32(frames), into: pcm.mutableAudioBufferList)
        guard status == noErr else { return }
        let t = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        themWriter?.append(pcm, atSeconds: t)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("Echo: system audio stream stopped: \(error.localizedDescription)")
        streamFailed = true
    }
}
