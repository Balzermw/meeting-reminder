import Foundation

/// Polls the calendar on a timer and fires `onAlert` when a meeting reaches its
/// lead time. Tracks which meetings have already alerted and handles snoozing.
///
/// Alerted/snoozed state is persisted so that relaunching the app (login item,
/// rebuild, crash) doesn't re-alert meetings you've already handled.
final class MeetingMonitor {
    var onAlert: ((Meeting) -> Void)?

    private let calendar: CalendarManager
    private var timer: Timer?

    /// Meetings we've already shown (and shouldn't re-show). Value = when recorded.
    private var alerted: [String: Date]
    /// Meetings snoozed until a future time; overrides the normal fire time.
    private var snoozedUntil: [String: Date]

    /// Don't alert for meetings that started more than this long ago (avoids a
    /// flood of stale alerts right after launch).
    private let graceAfter: TimeInterval = 5 * 60
    private let pollInterval: TimeInterval = 20
    /// Persisted entries older than this are dropped.
    private let retention: TimeInterval = 24 * 3600

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let alerted = "monitor.alerted"
        static let snoozed = "monitor.snoozedUntil"
    }

    init(calendar: CalendarManager) {
        self.calendar = calendar
        self.alerted = Self.load(Keys.alerted)
        self.snoozedUntil = Self.load(Keys.snoozed)
        prune()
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
        alerted[meetingID] = nil
        save()
    }

    func markDismissed(_ meetingID: String) {
        alerted[meetingID] = Date()
        snoozedUntil[meetingID] = nil
        save()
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

        var changed = false
        for m in meetings {
            guard alerted[m.id] == nil else { continue }

            let isSnoozed = snoozedUntil[m.id] != nil
            let fireAt = snoozedUntil[m.id] ?? m.start.addingTimeInterval(-lead)
            guard now >= fireAt else { continue }

            // Skip meetings that started long ago unless they were snoozed to now.
            if !isSnoozed && now > m.start.addingTimeInterval(graceAfter) { continue }

            alerted[m.id] = now
            snoozedUntil[m.id] = nil
            changed = true
            onAlert?(m)
        }
        if changed { save() }
    }

    // MARK: - Persistence

    private static func load(_ key: String) -> [String: Date] {
        let raw = UserDefaults.standard.dictionary(forKey: key) as? [String: Double] ?? [:]
        return raw.mapValues { Date(timeIntervalSince1970: $0) }
    }

    private func save() {
        prune()
        defaults.set(alerted.mapValues { $0.timeIntervalSince1970 }, forKey: Keys.alerted)
        defaults.set(snoozedUntil.mapValues { $0.timeIntervalSince1970 }, forKey: Keys.snoozed)
    }

    private func prune() {
        let cutoff = Date().addingTimeInterval(-retention)
        alerted = alerted.filter { $0.value > cutoff }
        snoozedUntil = snoozedUntil.filter { $0.value > cutoff }
    }
}
