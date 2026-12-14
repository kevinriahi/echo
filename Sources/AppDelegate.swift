import AppKit
import EventKit
import ServiceManagement

/// The menu bar item and the record > transcribe > save flow.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum State { case idle, starting, recording(CallRecorder, Recording), saving }
    private struct Recording { let me: URL; let them: URL }

    private var statusItem: NSStatusItem!
    private let calendar = CalendarService()
    private var state = State.idle

    private let recordItem = NSMenuItem(title: "Start recording", action: #selector(toggleRecording), keyEquivalent: "r")
    private let statusLine = NSMenuItem(title: "Ready", action: nil, keyEquivalent: "")
    private let nextMeetingItem = NSMenuItem(title: "Show next meeting", action: #selector(toggleNextMeeting), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Open at login", action: #selector(toggleLogin), keyEquivalent: "")

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.menu = buildMenu()
        statusItem.menu?.delegate = self // fills in the meetings each time the menu opens
        if let problem = Transcriber.setupProblem { setStatus(problem) }
        render()

        // Refresh the next-meeting label every 20 seconds and whenever the calendar changes.
        let ticker = Timer(timeInterval: 20, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in self?.render() }
        }
        RunLoop.main.add(ticker, forMode: .common) // keeps updating while the menu is open
        Task {
            await calendar.requestAccess()
            calendar.observeChanges { self.render() } // the delegate lives as long as the app
            render()
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        let consent = NSMenuItem(title: "Tip: ask \u{201C}Mind if I take notes?\u{201D}", action: nil, keyEquivalent: "")
        let name = NSMenuItem(title: "Your name in transcripts...", action: #selector(editName), keyEquivalent: "")
        let folder = NSMenuItem(title: "Show transcripts", action: #selector(openTranscripts), keyEquivalent: "o")
        let quit = NSMenuItem(title: "Quit Echo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        [recordItem, nextMeetingItem, loginItem, name, folder].forEach { $0.target = self }
        [consent, statusLine].forEach { $0.isEnabled = false }
        nextMeetingItem.state = Settings.showNextMeeting ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        [recordItem, consent, .separator(), statusLine, .separator(),
         folder, name, nextMeetingItem, loginItem, .separator(), quit].forEach(menu.addItem)
        return menu
    }

    // MARK: Recording

    @objc private func toggleRecording() {
        switch state {
        case .idle: startRecording()
        case .recording(let recorder, let files): stopRecording(recorder, files)
        case .starting, .saving: break
        }
    }

    private func startRecording() {
        let stamp = Int(Date().timeIntervalSince1970)
        let files = Recording(me: Storage.recordings.appendingPathComponent("\(stamp)-me.wav"),
                              them: Storage.recordings.appendingPathComponent("\(stamp)-them.wav"))
        let recorder = CallRecorder()
        state = .starting
        setStatus("Starting...")
        Task {
            do {
                try await recorder.start(themURL: files.them, meURL: files.me)
                state = .recording(recorder, files)
                recordItem.title = "Stop recording"
                startClock()
            } catch {
                await recorder.stop()
                deleteAudio(files) // nothing useful was recorded
                state = .idle
                setStatus("Could not start: \(error.localizedDescription)")
            }
        }
    }

    /// One-second timer for the REC badge while recording.
    private func startClock() {
        let clock = Timer(timeInterval: 1, repeats: true) { timer in
            MainActor.assumeIsolated { [weak self] in
                guard let self, case .recording = self.state else { timer.invalidate(); return }
                self.render()
            }
        }
        RunLoop.main.add(clock, forMode: .common)
        render()
    }

    private func stopRecording(_ recorder: CallRecorder, _ files: Recording) {
        state = .saving
        recordItem.title = "Start recording"
        render()
        let start = recorder.startDate
        let minutes = max(1, Int((Date().timeIntervalSince(start) / 60).rounded()))
        let event = calendar.meeting(near: start)
        let language = Settings.language

        Task {
            await recorder.stop()
            // Transcription starts straight away, so naming the call does not delay it.
            let transcription = Task.detached {
                try await Transcriber.transcribeCall(me: files.me, them: files.them, language: language)
            }
            let title = askTitle(suggestion: event.map(CalendarService.displayTitle) ?? "")
            let them = event.flatMap(CalendarService.guestName) ?? title.components(separatedBy: ",").first ?? ""
            setStatus("Transcribing... (about a minute)")
            do {
                let turns = try await transcription.value
                let fallback = "Call, \(Format.longDate(start))"
                try Storage.saveTranscript(title: title.isEmpty ? fallback : title, start: start, minutes: minutes,
                                           turns: turns, them: them.isEmpty ? "Them" : them)
                deleteAudio(files)
                setStatus("Saved: \(title.isEmpty ? fallback : title)")
            } catch {
                keepAudio(files, title: title, start: start)
                setStatus("Audio kept, transcription failed: \(error.localizedDescription)")
            }
            state = .idle
            render()
        }
    }

    /// Small box shown after Stop. Returns an empty string if skipped.
    private func askTitle(suggestion: String) -> String {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = suggestion
        field.placeholderString = "Name, company"
        let answer = prompt("Who was this call with?", detail: "Name and company, for example: Mike Smith, Cool Air",
                            field: field, buttons: ["Save", "Skip"])
        return answer ? field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    private func deleteAudio(_ files: Recording) {
        [files.me, files.them].forEach { try? FileManager.default.removeItem(at: $0) }
    }

    /// If transcription fails, the audio is renamed so the call can still be found.
    private func keepAudio(_ files: Recording, title: String, start: Date) {
        let base = Storage.fileName(title.isEmpty ? "Call" : title, start: start)
        for (url, side) in [(files.me, "me"), (files.them, "them")] {
            try? FileManager.default.moveItem(at: url, to: Storage.recordings.appendingPathComponent("\(base) - \(side).wav"))
        }
    }

    // MARK: Menu bar

    /// Idle: icon plus the next meeting, like "Mike Smith  in 53m". Recording: red REC timer.
    /// Recording with a problem: orange CHECK timer.
    private func render() {
        guard let button = statusItem?.button else { return }
        var badge: NSColor?
        var label = ""
        var bold = true
        switch state {
        case .idle, .starting:
            bold = false
            if Settings.showNextMeeting, let event = calendar.nextMeeting() {
                let title = Format.truncate(CalendarService.displayTitle(event), to: 24)
                label = " \(title)  \(Format.startsIn(event.startDate))"
            }
        case .recording(let recorder, _):
            let time = Format.elapsed(since: recorder.startDate)
            if let problem = recorder.problem() {
                badge = .systemOrange
                label = " CHECK \(time)"
                setStatus("Check: \(problem)")
            } else {
                badge = .systemRed
                label = " REC \(time)"
                setStatus("Recording  \(time)")
            }
        case .saving:
            label = " Saving"
        }
        button.image = StatusIcon.image(badge: badge)
        button.imagePosition = label.isEmpty ? .imageOnly : .imageLeading
        button.attributedTitle = NSAttributedString(string: label, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: bold ? .bold : .regular),
            .foregroundColor: badge ?? .labelColor,
        ])
    }

    // MARK: Agenda

    private static let agendaTag = 900

    /// Today's and tomorrow's meetings at the top of the menu, rebuilt each time it opens.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.items.filter { $0.tag == Self.agendaTag }.forEach(menu.removeItem)
        let now = Date()
        var items: [NSMenuItem] = []
        for (day, events) in calendar.agenda(now: now) {
            items.append(.sectionHeader(title: day))
            if events.isEmpty {
                let none = NSMenuItem(title: "No meetings", action: nil, keyEquivalent: "")
                none.isEnabled = false
                items.append(none)
            }
            items += events.map { agendaItem($0, now: now) }
        }
        items.append(.separator())
        for (index, item) in items.enumerated() {
            item.tag = Self.agendaTag
            menu.insertItem(item, at: index)
        }
    }

    /// "2pm     Mike Smith  now  Join": past meetings greyed, the current one marked, a Join hint when there is a video link.
    private func agendaItem(_ event: EKEvent, now: Date) -> NSMenuItem {
        let link = CalendarService.joinLink(event)
        let isOver = event.endDate <= now
        let isOn = !isOver && event.startDate <= now
        let item = NSMenuItem(title: "", action: #selector(openMeeting(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = link
        item.toolTip = link.map { "Join on \($0.host ?? "video call")" } ?? event.location

        let line = NSMutableAttributedString(string: Format.time(event.startDate).padding(toLength: 8, withPad: " ", startingAt: 0), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor])
        line.append(NSAttributedString(string: CalendarService.displayTitle(event), attributes: [
            .font: NSFont.menuFont(ofSize: 13), .foregroundColor: isOver ? NSColor.tertiaryLabelColor : NSColor.labelColor]))
        if isOn {
            line.append(NSAttributedString(string: "  now", attributes: [.font: NSFont.boldSystemFont(ofSize: 12), .foregroundColor: NSColor.systemRed]))
        }
        if link != nil && !isOver {
            line.append(NSAttributedString(string: "  Join", attributes: [.font: NSFont.menuFont(ofSize: 12), .foregroundColor: NSColor.controlAccentColor]))
        }
        item.attributedTitle = line
        return item
    }

    /// Opens the meeting's video link, or the Calendar app if it has none.
    @objc private func openMeeting(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL {
            NSWorkspace.shared.open(url)
        } else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }

    private func setStatus(_ text: String) {
        statusLine.title = Format.truncate(text, to: 70)
        statusItem?.button?.toolTip = "Echo: \(text)"
    }

    // MARK: Settings

    @objc private func toggleNextMeeting() {
        Settings.showNextMeeting.toggle()
        nextMeetingItem.state = Settings.showNextMeeting ? .on : .off
        render()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            setStatus("Login setting failed: \(error.localizedDescription)")
        }
        loginItem.state = service.status == .enabled ? .on : .off
    }

    @objc private func editName() {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = Settings.userName
        if prompt("Your name in transcripts", detail: "Your lines are labelled with this name.", field: field, buttons: ["Save", "Cancel"]) {
            Settings.userName = field.stringValue
        }
    }

    @objc private func openTranscripts() { NSWorkspace.shared.open(Storage.transcripts) }

    /// Shows a dialog with one text field. Returns true if the first button was pressed.
    private func prompt(_ title: String, detail: String, field: NSTextField, buttons: [String]) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.accessoryView = field
        buttons.forEach { alert.addButton(withTitle: $0) }
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
