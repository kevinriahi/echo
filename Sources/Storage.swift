import Foundation

/// Where Echo keeps its files. Everything stays on this Mac, readable only by this user.
enum Storage {
    /// ~/Library/Application Support/Echo
    static let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Echo", isDirectory: true)

    static var recordings: URL { folder("recordings") } // audio, deleted once transcribed
    static var transcripts: URL { folder("Calls") }     // one text file per call
    static var models: URL { folder("models") }        // Whisper models, from scripts/install.sh

    /// Creates the folder if needed, private to this user (0700).
    private static func folder(_ name: String) -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        let fm = FileManager.default
        let privateDir: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try? fm.createDirectory(at: url, withIntermediateDirectories: true, attributes: privateDir)
        try? fm.setAttributes(privateDir, ofItemAtPath: root.path)
        return url
    }

    /// Writes a call's transcript as plain text and returns its location. Never overwrites a file.
    @discardableResult
    static func saveTranscript(title: String, start: Date, minutes: Int, turns: [Segment], them: String) throws -> URL {
        let me = Settings.userName.isEmpty ? "Me" : Settings.userName
        let lines = turns.map { turn in
            let s = turn.startMs / 1000
            let time = String(format: "%02d:%02d", s / 60, s % 60)
            return "[\(time)] \(turn.speaker == .me ? me : them): \(turn.text)"
        }
        let body = "\(title)\n\(Format.longDate(start)), \(minutes) min\n\n\(lines.joined(separator: "\n"))\n"
        let url = uniqueURL(base: "\(fileName(title, start: start)) - \(minutes) min", ext: "txt")
        try Data(body.utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return url
    }

    /// "2026-11-30 Mon 14.05 - Mike Smith, Cool Air": sorts by date and reads at a glance.
    static func fileName(_ title: String, start: Date) -> String {
        let unsafe = CharacterSet(charactersIn: "/:\\").union(.newlines).union(.controlCharacters)
        let safe = title.components(separatedBy: unsafe).joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let name = safe.isEmpty ? "Call" : String(safe.prefix(80))
        return "\(Format.fileDate(start)) - \(name)"
    }

    private static func uniqueURL(base: String, ext: String) -> URL {
        var url = transcripts.appendingPathComponent(base).appendingPathExtension(ext)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = transcripts.appendingPathComponent("\(base) (\(n))").appendingPathExtension(ext)
            n += 1
        }
        return url
    }
}

enum Format {
    private static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = pattern
        f.amSymbol = "am"
        f.pmSymbol = "pm"
        return f
    }
    private static let long = formatter("EEE d MMM yyyy, h.mma")
    private static let file = formatter("yyyy-MM-dd EEE HH.mm")
    private static let hour = formatter("ha")
    private static let hourMinute = formatter("h.mma")

    /// "2pm", "3.30pm"
    static func time(_ d: Date) -> String {
        (Calendar.current.component(.minute, from: d) == 0 ? hour : hourMinute).string(from: d)
    }

    /// "Fri 11 Dec 2026, 3.30pm"
    static func longDate(_ d: Date) -> String { long.string(from: d) }
    static func fileDate(_ d: Date) -> String { file.string(from: d) }

    /// "now", "in 7m", "in 1h 20m", "in 3h".
    static func startsIn(_ start: Date, now: Date = Date()) -> String {
        let mins = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        guard mins > 0 else { return "now" }
        guard mins >= 60 else { return "in \(mins)m" }
        let (h, m) = (mins / 60, mins % 60)
        return m == 0 ? "in \(h)h" : "in \(h)h \(m)m"
    }

    /// "0:42", "12:05": elapsed time for the recording badge.
    static func elapsed(since start: Date) -> String {
        let s = max(0, Int(Date().timeIntervalSince(start)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Shortens text for the menu bar, ending with an ellipsis.
    static func truncate(_ s: String, to max: Int) -> String {
        s.count > max ? s.prefix(max - 1).trimmingCharacters(in: .whitespaces) + "\u{2026}" : s
    }
}
