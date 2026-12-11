import EventKit

/// Read-only access to the calendars set up on this Mac (System Settings > Internet Accounts).
/// Used to show the next meeting and to suggest a name for each recording.
@MainActor
final class CalendarService {
    private let store = EKEventStore()
    private var hasAccess = EKEventStore.authorizationStatus(for: .event) == .fullAccess

    func requestAccess() async {
        if !hasAccess { hasAccess = (try? await store.requestFullAccessToEvents()) ?? false }
    }

    /// Calls `handler` whenever an event is added, moved or deleted.
    func observeChanges(_ handler: @escaping @MainActor () -> Void) {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated(handler)
        }
    }

    /// The meeting on now or starting next, today only. A meeting more than
    /// 10 minutes in counts as under way, so the following one takes over.
    func nextMeeting(now: Date = Date()) -> EKEvent? {
        let endOfDay = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
        return meetings(from: now.addingTimeInterval(-6 * 3600), to: endOfDay)
            .filter { $0.endDate > now && $0.startDate > now.addingTimeInterval(-10 * 60) }
            .min { $0.startDate < $1.startDate }
    }

    /// The meeting starting closest to `date`, within 10 minutes either side. Nil for unplanned calls.
    func meeting(near date: Date) -> EKEvent? {
        let slack: TimeInterval = 10 * 60
        return meetings(from: date.addingTimeInterval(-slack), to: date.addingTimeInterval(slack))
            .min { abs($0.startDate.timeIntervalSince(date)) < abs($1.startDate.timeIntervalSince(date)) }
    }

    /// Timed events that are not cancelled, declined or placeholder holds.
    private func meetings(from start: Date, to end: Date) -> [EKEvent] {
        guard hasAccess else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).filter { event in
            let title = event.title ?? ""
            let me = event.attendees?.first(where: \.isCurrentUser)
            return !event.isAllDay && event.status != .canceled && me?.participantStatus != .declined
                && !title.isEmpty && !title.hasPrefix("Hold:")
        }
    }

    /// The event's title without the user's own name, e.g. "Mike Smith / Jane Doe" becomes "Mike Smith".
    static func displayTitle(_ event: EKEvent) -> String {
        let title = event.title ?? ""
        let me = Settings.userName.lowercased()
        guard !me.isEmpty, title.contains("/") else { return title }
        let others = title.split(separator: "/")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.lowercased().contains(me) }
        return others.isEmpty ? title : others.joined(separator: " / ")
    }

    /// First other attendee's name, used as the other speaker's label.
    static func guestName(_ event: EKEvent) -> String? {
        event.attendees?.first { !$0.isCurrentUser && $0.participantType == .person }?.name
    }
}
