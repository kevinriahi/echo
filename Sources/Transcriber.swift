import Foundation

enum Speaker: Sendable { case me, them }

struct Segment: Sendable {
    let startMs: Int
    let endMs: Int
    let speaker: Speaker
    var text: String
}

/// Transcribes audio on this Mac with whisper.cpp. No audio or text leaves the machine.
enum Transcriber {
    static let model = Storage.models.appendingPathComponent("ggml-large-v3-turbo-q5_0.bin")
    static let vadModel = Storage.models.appendingPathComponent("ggml-silero-v5.1.2.bin")

    /// whisper-cli from Homebrew (Apple silicon or Intel location).
    static var whisperCLI: URL? {
        ["/opt/homebrew/bin/whisper-cli", "/usr/local/bin/whisper-cli"]
            .first(where: FileManager.default.isExecutableFile(atPath:))
            .map(URL.init(fileURLWithPath:))
    }

    /// Nil when ready, otherwise what is missing and how to fix it.
    static var setupProblem: String? {
        if whisperCLI == nil { return "Speech engine not installed. Run scripts/install.sh." }
        if !FileManager.default.fileExists(atPath: model.path) { return "Speech model missing. Run scripts/install.sh." }
        return nil
    }

    /// Transcribes both sides in parallel and merges them into one conversation.
    static func transcribeCall(me: URL, them: URL, language: String) async throws -> [Segment] {
        async let mine = Task.detached { try transcribe(me, speaker: .me, language: language) }.value
        async let theirs = Task.detached { try transcribe(them, speaker: .them, language: language) }.value
        return merge(me: try await mine, them: try await theirs)
    }

    /// Runs whisper-cli on one track. Arguments are passed directly, never through a shell.
    static func transcribe(_ wav: URL, speaker: Speaker, language: String) throws -> [Segment] {
        if let problem = setupProblem { throw EchoError(problem) }
        let outBase = wav.deletingPathExtension().path
        let jsonURL = URL(fileURLWithPath: outBase + ".json")
        defer { try? FileManager.default.removeItem(at: jsonURL) }

        let threads = max(4, ProcessInfo.processInfo.activeProcessorCount - 2)
        var args = ["-m", model.path, "-f", wav.path, "-l", language, "-oj", "-of", outBase, "-np", "-sns", "-t", String(threads)]
        if FileManager.default.fileExists(atPath: vadModel.path) { args += ["--vad", "-vm", vadModel.path] }

        let process = Process()
        process.executableURL = whisperCLI
        process.arguments = args
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        let errorText = errors.fileHandleForReading.readDataToEndOfFile() // drain before waiting, so a full pipe cannot stall it
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw EchoError("Transcription failed: \(String(decoding: errorText, as: UTF8.self).suffix(300))")
        }
        return try parse(Data(contentsOf: jsonURL), speaker: speaker)
    }

    private struct WhisperOutput: Decodable {
        struct Item: Decodable {
            struct Offsets: Decodable { let from: Int; let to: Int }
            let offsets: Offsets
            let text: String
        }
        let transcription: [Item]
    }

    static func parse(_ data: Data, speaker: Speaker) throws -> [Segment] {
        try JSONDecoder().decode(WhisperOutput.self, from: data).transcription.compactMap { item in
            let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return isNoise(text) ? nil : Segment(startMs: item.offsets.from, endMs: item.offsets.to, speaker: speaker, text: text)
        }
    }

    /// Whisper's markers for silence or music, such as "[BLANK_AUDIO]" or "(music)".
    static func isNoise(_ text: String) -> Bool {
        if text.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)).isEmpty { return true }
        return (text.hasPrefix("[") && text.hasSuffix("]")) || (text.hasPrefix("(") && text.hasSuffix(")"))
    }

    /// Interleaves both tracks by time, drops mic lines that are only the other person's voice
    /// leaking through the speakers, and joins consecutive lines from the same speaker.
    static func merge(me: [Segment], them: [Segment]) -> [Segment] {
        let mine = me.filter { m in
            !them.contains { t in
                t.startMs < m.endMs + 1500 && m.startMs < t.endMs + 1500 && similarity(m.text, t.text) > 0.5
            }
        }
        var turns: [Segment] = []
        for seg in (mine + them).sorted(by: { $0.startMs < $1.startMs }) {
            if let last = turns.last, last.speaker == seg.speaker, seg.startMs - last.endMs < 2500 {
                turns[turns.count - 1] = Segment(startMs: last.startMs, endMs: max(last.endMs, seg.endMs),
                                                 speaker: last.speaker, text: last.text + " " + seg.text)
            } else {
                turns.append(seg)
            }
        }
        return turns
    }

    /// Share of words (3+ letters) the two lines have in common, from 0 to 1.
    static func similarity(_ a: String, _ b: String) -> Double {
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count > 2 })
        }
        let (wa, wb) = (words(a), words(b))
        guard !wa.isEmpty, !wb.isEmpty else { return 0 }
        return Double(wa.intersection(wb).count) / Double(min(wa.count, wb.count))
    }
}

struct EchoError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
