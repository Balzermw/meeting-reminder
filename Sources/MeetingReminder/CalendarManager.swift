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

        // Keyed by Meeting.id so the same meeting present in more than one
        // calendar/account collapses to a single entry (preferring the copy that
        // has a join link).
        var unique: [String: Meeting] = [:]
        for event in events {
            guard !event.isAllDay else { continue }
            guard event.status != .canceled else { continue }
            guard let title = event.title, !title.isEmpty else { continue }
            if !wantsAlert(for: event) { continue }

            let join = extractJoinURL(notes: event.notes, location: event.location, url: event.url)
            let hasOtherAttendees = (event.attendees?.count ?? 0) > 1
            if onlyWithAttendeesOrLinks && join == nil && !hasOtherAttendees {
                continue
            }
            let meeting = Meeting(event: event, joinURL: join)
            if let existing = unique[meeting.id], existing.joinURL != nil || meeting.joinURL == nil {
                continue
            }
            unique[meeting.id] = meeting
        }
        return unique.values.sorted {
            $0.start != $1.start ? $0.start < $1.start : $0.title < $1.title
        }
    }

    /// Your own response to an invite, or nil when you aren't an attendee
    /// (events you created, subscribed/shared calendars).
    func myResponse(_ event: EKEvent) -> EKParticipantStatus? {
        event.attendees?.first(where: { $0.isCurrentUser })?.participantStatus
    }

    /// Decides from *your* response whether an event deserves an alert.
    /// Declined never alerts. With "only accepted" on (default) only meetings you
    /// accepted alert: tentative and unanswered invites stay silent. Exchange
    /// reports "no response" as `.unknown`, and list/broadcast invites you aren't
    /// personally on (office hours etc.) show up with you missing from the
    /// attendee list.
    private func wantsAlert(for event: EKEvent) -> Bool {
        if event.organizer?.isCurrentUser == true { return true }   // your meeting
        let strict = AppSettings.shared.onlyAccepted

        guard let response = myResponse(event) else {
            // Not on the attendee list: a personal block if nobody else is
            // invited, otherwise a list invite you haven't accepted.
            let hasOtherAttendees = (event.attendees?.count ?? 0) > 0
            return !(strict && hasOtherAttendees)
        }
        switch response {
        case .declined: return false
        case .accepted: return true
        default: return !strict     // tentative, no response, etc.
        }
    }
}
