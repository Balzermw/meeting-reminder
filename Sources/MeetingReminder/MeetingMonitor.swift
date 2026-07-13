import Foundation

/// Polls the calendar on a timer and fires `onAlert` when a meeting reaches its
/// lead time. Tracks which meetings have already alerted and handles snoozing.
final class MeetingMonitor {
    var onAlert: ((Meeting) -> Void)?

    private let calendar: CalendarManager
    private var timer: Timer?

    /// Meetings we've already shown (and shouldn't re-show).
    private var alerted: Set<String> = []
    /// Meetings snoozed until a future time; overrides the normal fire time.
    private var snoozedUntil: [String: Date] = [:]

    /// Don't alert for meetings that started more than this long ago (avoids a
    /// flood of stale alerts right after launch).
    private let graceAfter: TimeInterval = 5 * 60
    private let pollInterval: TimeInterval = 20

    init(calendar: CalendarManager) {
        self.calendar = calendar
    }

    func start() {
        stop()
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func snooze(_ meetingID: String, minutes: Int) {
        snoozedUntil[meetingID] = Date().addingTimeInterval(TimeInterval(minutes * 60))
        alerted.remove(meetingID)
    }

    func markDismissed(_ meetingID: String) {
        alerted.insert(meetingID)
        snoozedUntil[meetingID] = nil
    }

    /// The next upcoming meeting (for the menu-bar display).
    func nextMeeting() -> Meeting? {
        let now = Date()
        let list = calendar.meetings(
            from: now.addingTimeInterval(-60),
            to: now.addingTimeInterval(24 * 3600),
            onlyWithAttendeesOrLinks: AppSettings.shared.onlyWithAttendeesOrLinks)
        return list.first { $0.start > now.addingTimeInterval(-60) }
    }

    private func tick() {
        let now = Date()
        let lead = TimeInterval(AppSettings.shared.leadMinutes * 60)
        let meetings = calendar.meetings(
            from: now.addingTimeInterval(-graceAfter),
            to: now.addingTimeInterval(max(lead, 15 * 60) + 60),
            onlyWithAttendeesOrLinks: AppSettings.shared.onlyWithAttendeesOrLinks)

        for m in meetings {
            guard !alerted.contains(m.id) else { continue }

            let isSnoozed = snoozedUntil[m.id] != nil
            let fireAt = snoozedUntil[m.id] ?? m.start.addingTimeInterval(-lead)
            guard now >= fireAt else { continue }

            // Skip meetings that started long ago unless they were snoozed to now.
            if !isSnoozed && now > m.start.addingTimeInterval(graceAfter) { continue }

            alerted.insert(m.id)
            snoozedUntil[m.id] = nil
            onAlert?(m)
        }
    }
}
