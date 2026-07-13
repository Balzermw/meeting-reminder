import EventKit
import AppKit

/// Reads meetings from macOS Calendar (which includes your synced Outlook/Exchange
/// account) via EventKit.
final class CalendarManager {
    let store = EKEventStore()

    var isAuthorized: Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    /// Prompts for Calendar access (or returns the current decision).
    func requestAccess(_ completion: @escaping (Bool) -> Void) {
        store.requestFullAccessToEvents { granted, error in
            if let error = error { NSLog("Calendar access error: \(error)") }
            DispatchQueue.main.async { completion(granted) }
        }
    }

    /// Returns non-all-day, non-cancelled, non-declined meetings in the window,
    /// sorted by start time.
    func meetings(from start: Date, to end: Date, onlyWithAttendeesOrLinks: Bool) -> [Meeting] {
        guard isAuthorized, end > start else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate)

        var result: [Meeting] = []
        for event in events {
            guard !event.isAllDay else { continue }
            guard event.status != .canceled else { continue }
            guard let title = event.title, !title.isEmpty else { continue }
            if isDeclinedByMe(event) { continue }

            let join = extractJoinURL(notes: event.notes, location: event.location, url: event.url)
            let hasOtherAttendees = (event.attendees?.count ?? 0) > 1
            if onlyWithAttendeesOrLinks && join == nil && !hasOtherAttendees {
                continue
            }
            result.append(Meeting(event: event, joinURL: join))
        }
        return result.sorted { $0.start < $1.start }
    }

    private func isDeclinedByMe(_ event: EKEvent) -> Bool {
        guard let attendees = event.attendees else { return false }
        for attendee in attendees where attendee.isCurrentUser {
            return attendee.participantStatus == .declined
        }
        return false
    }
}
