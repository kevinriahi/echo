import Foundation

/// User preferences, kept in the app's own defaults.
enum Settings {
    private static let defaults = UserDefaults.standard

    /// How the user appears in transcripts. Defaults to the Mac account's full name.
    static var userName: String {
        get { defaults.string(forKey: "userName") ?? NSFullUserName() }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "userName") }
    }

    /// Whether the next meeting is shown beside the menu bar icon.
    static var showNextMeeting: Bool {
        get { defaults.object(forKey: "showNextMeeting") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showNextMeeting") }
    }

    /// Spoken language for transcription: a code such as "en" or "sv", or "auto" to detect it.
    static var language: String {
        get { defaults.string(forKey: "language") ?? "auto" }
        set { defaults.set(newValue, forKey: "language") }
    }
}
