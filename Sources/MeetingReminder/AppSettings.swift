import Foundation

/// User preferences, persisted in UserDefaults.
final class AppSettings {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    private init() {
        d.register(defaults: [
            Keys.leadMinutes: 1,
            Keys.snoozeMinutes: 5,
            Keys.playSound: true,
            Keys.onlyWithAttendeesOrLinks: true,
            Keys.onlyAccepted: true,
            Keys.fullScreenTakeover: true,
        ])
    }

    private enum Keys {
        static let leadMinutes = "leadMinutes"
        static let snoozeMinutes = "snoozeMinutes"
        static let playSound = "playSound"
        static let onlyWithAttendeesOrLinks = "onlyWithAttendeesOrLinks"
        static let onlyAccepted = "onlyAccepted"
        static let fullScreenTakeover = "fullScreenTakeover"
    }

    /// How many minutes before a meeting starts to show the alert.
    var leadMinutes: Int {
        get { d.integer(forKey: Keys.leadMinutes) }
        set { d.set(newValue, forKey: Keys.leadMinutes) }
    }

    /// How long "Snooze" defers the alert.
    var snoozeMinutes: Int {
        get { d.integer(forKey: Keys.snoozeMinutes) }
        set { d.set(newValue, forKey: Keys.snoozeMinutes) }
    }

    /// Play a sound when the alert appears.
    var playSound: Bool {
        get { d.bool(forKey: Keys.playSound) }
        set { d.set(newValue, forKey: Keys.playSound) }
    }

    /// Only alert for real meetings (have other attendees or a join link),
    /// skipping personal reminders / blocked-time entries.
    var onlyWithAttendeesOrLinks: Bool {
        get { d.bool(forKey: Keys.onlyWithAttendeesOrLinks) }
        set { d.set(newValue, forKey: Keys.onlyWithAttendeesOrLinks) }
    }

    /// Only alert for invites you've accepted, meetings you organize, and personal
    /// events. Skips tentative and unanswered invites and list/broadcast invites
    /// you aren't personally on. Declined meetings never alert.
    var onlyAccepted: Bool {
        get { d.bool(forKey: Keys.onlyAccepted) }
        set { d.set(newValue, forKey: Keys.onlyAccepted) }
    }

    /// When true, the alert dims every display and takes over the whole screen.
    /// When false, it shows as a big floating window.
    var fullScreenTakeover: Bool {
        get { d.bool(forKey: Keys.fullScreenTakeover) }
        set { d.set(newValue, forKey: Keys.fullScreenTakeover) }
    }
}
