import Cocoa
import EventKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let calendar = CalendarManager()
    private var monitor: MeetingMonitor!
    /// The one alert window on screen; it lists every meeting currently alerting.
    private var activeAlert: AlertWindowController?
    /// Meetings that fired while the previous window was still animating out.
    private var pendingAlerts: [AlertGroup.Item] = []
    private var expiryTimer: Timer?

    /// How long an unattended alert stays up after the meeting starts.
    private static let alertLifetime: TimeInterval = 10 * 60
    private var menuRefreshTimer: Timer?

    private let leadOptions = [0, 1, 2, 5, 10, 15]

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        monitor = MeetingMonitor(calendar: calendar)
        monitor.onAlert = { [weak self] meeting in self?.showAlert(for: meeting) }

        calendar.requestAccess { [weak self] granted in
            guard let self else { return }
            if granted { self.monitor.start() }
            self.updateStatusIcon()
            self.refreshMenu()
            if CommandLine.arguments.contains("--dump") {
                self.dumpCalendars(granted: granted)
            }
        }

        updateStatusIcon()
        refreshMenu()

        // Keep the menu's "next meeting" line fresh.
        menuRefreshTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.refreshMenu()
        }

        // Hidden flag for verifying the alert without clicking the menu.
        if CommandLine.arguments.contains("--test-alert") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.showAlert(for: .sample())
            }
        }
        // Hidden flag for verifying the multi-meeting layout (three at once).
        if CommandLine.arguments.contains("--test-group") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                for title in ["Veza Standup", "R&H A/V Huddle", "Veza Joiner Working Session"] {
                    self?.showAlert(for: .sample(title))
                }
            }
        }
    }

    // MARK: - Status item & menu

    private func updateStatusIcon() {
        let symbol = calendar.isAuthorized ? "bell.badge" : "bell.slash"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Meeting Reminder")
        image?.isTemplate = true
        statusItem.button?.image = image
    }

    private func refreshMenu() {
        let menu = NSMenu()

        if !calendar.isAuthorized {
            menu.addItem(disabledItem("⚠️ Calendar access not granted"))
            menu.addItem(actionItem("Enable Calendar Access…", #selector(openPrivacySettings)))
            menu.addItem(.separator())
        } else if let next = monitor.nextMeeting() {
            let f = DateFormatter(); f.timeStyle = .short
            menu.addItem(disabledItem("Next: \(next.title)"))
            menu.addItem(disabledItem("      \(f.string(from: next.start))"))
        } else {
            menu.addItem(disabledItem("No upcoming meetings"))
        }

        menu.addItem(.separator())
        menu.addItem(actionItem("Test Alert", #selector(testAlert)))

        // Lead-time submenu.
        let leadItem = NSMenuItem(title: "Alert Before Meeting", action: nil, keyEquivalent: "")
        let leadMenu = NSMenu()
        for minutes in leadOptions {
            let title = minutes == 0 ? "At start time" : "\(minutes) min before"
            let item = NSMenuItem(title: title, action: #selector(setLead(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = minutes
            item.state = (minutes == AppSettings.shared.leadMinutes) ? .on : .off
            leadMenu.addItem(item)
        }
        leadItem.submenu = leadMenu
        menu.addItem(leadItem)

        menu.addItem(toggleItem("Full-Screen Takeover",
                                #selector(toggleFullScreen),
                                on: AppSettings.shared.fullScreenTakeover))
        menu.addItem(toggleItem("Only Real Meetings (attendees/links)",
                                #selector(toggleOnlyMeetings),
                                on: AppSettings.shared.onlyWithAttendeesOrLinks))
        menu.addItem(toggleItem("Only Accepted Meetings",
                                #selector(toggleOnlyAccepted),
                                on: AppSettings.shared.onlyAccepted))
        menu.addItem(toggleItem("Play Sound", #selector(togglePlaySound),
                                on: AppSettings.shared.playSound))
        menu.addItem(toggleItem("Launch at Login", #selector(toggleLaunchAtLogin),
                                on: SMAppService.mainApp.status == .enabled))

        menu.addItem(.separator())
        menu.addItem(actionItem("Quit Meeting Reminder", #selector(quit)))

        statusItem.menu = menu
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func actionItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func toggleItem(_ title: String, _ action: Selector, on: Bool) -> NSMenuItem {
        let item = actionItem(title, action)
        item.state = on ? .on : .off
        return item
    }

    // MARK: - Alerts

    /// Shows a meeting's alert. Everything that fires around the same time shares
    /// ONE window: if an alert is already on screen the meeting is added to it as
    /// another row, so simultaneous / back-to-back meetings are cleared in one
    /// place instead of one full-screen card after another.
    ///
    /// Nothing lingers: each meeting auto-dismisses `alertLifetime` after it starts
    /// (or after it fired, if that was later, e.g. a snooze), so coming back after
    /// being away doesn't mean clicking through meetings that are already over.
    private func showAlert(for meeting: Meeting) {
        let item = AlertGroup.Item(
            meeting: meeting,
            prep: PrepStore.prep(for: meeting),
            expiresAt: max(meeting.start, Date()).addingTimeInterval(Self.alertLifetime))

        if activeAlert?.group.contains(meeting.id) == true { return }
        if pendingAlerts.contains(where: { $0.id == meeting.id }) { return }

        guard let alert = activeAlert else {
            present([item])
            return
        }
        if alert.isClosing {
            pendingAlerts.append(item)      // window is animating out; open a fresh one after
        } else {
            alert.group.add(item)
            scheduleExpiry()
        }
    }

    private func present(_ items: [AlertGroup.Item]) {
        // Anything that went stale while waiting is skipped. (It's already recorded
        // as alerted, so it won't come back.)
        let live = items.filter { $0.expiresAt > Date() }
        guard !live.isEmpty else { return }

        let controller = AlertWindowController(
            items: live,
            snoozeMinutes: AppSettings.shared.snoozeMinutes,
            fullScreen: AppSettings.shared.fullScreenTakeover,
            onJoin: { [weak self] meeting in
                guard self?.take(meeting.id) == true else { return }
                if let url = meeting.joinURL { NSWorkspace.shared.open(url) }
                self?.monitor.markDismissed(meeting.id)
            },
            onSnooze: { [weak self] meeting in
                guard self?.take(meeting.id) == true else { return }
                self?.monitor.snooze(meeting.id, minutes: AppSettings.shared.snoozeMinutes)
            },
            onDismiss: { [weak self] meeting in
                guard self?.take(meeting.id) == true else { return }
                self?.monitor.markDismissed(meeting.id)
            },
            onDismissAll: { [weak self] in
                self?.dismissAll()
            })
        activeAlert = controller
        controller.show(playSound: AppSettings.shared.playSound)
        scheduleExpiry()
    }

    /// Claims one meeting's button press. Returns false when it was already handled
    /// (a double-click) or the window is on its way out, so the caller does nothing.
    /// Otherwise removes that meeting's row — or, if it was the last one, closes
    /// the window (leaving the row in place so it doesn't flash empty while fading).
    private func take(_ id: String) -> Bool {
        guard let alert = activeAlert, !alert.isClosing, alert.group.contains(id) else { return false }
        if alert.group.items.count > 1 {
            alert.group.remove(id)
            scheduleExpiry()
        } else {
            closeAlert()
        }
        return true
    }

    private func dismissAll() {
        guard let alert = activeAlert, !alert.isClosing else { return }
        for item in alert.group.items { monitor.markDismissed(item.id) }
        closeAlert()
    }

    /// One timer, aimed at whichever meeting in the window expires first.
    private func scheduleExpiry() {
        expiryTimer?.invalidate()
        expiryTimer = nil
        guard let alert = activeAlert, !alert.isClosing,
              let next = alert.group.items.map(\.expiresAt).min() else { return }
        expiryTimer = Timer.scheduledTimer(withTimeInterval: max(0, next.timeIntervalSinceNow),
                                           repeats: false) { [weak self] _ in
            self?.expireStale()
        }
    }

    /// Auto-dismisses meetings nobody acted on. Same path as clicking Dismiss.
    private func expireStale() {
        guard let alert = activeAlert, !alert.isClosing else { return }
        let now = Date()
        let stale = alert.group.items.filter { $0.expiresAt <= now }
        for item in stale { monitor.markDismissed(item.id) }
        if stale.count == alert.group.items.count {
            closeAlert()
        } else {
            for item in stale { alert.group.remove(item.id) }
            scheduleExpiry()
        }
    }

    /// Animates the window out, then opens a fresh one for any meetings that fired
    /// in the meantime.
    private func closeAlert() {
        guard let controller = activeAlert else { return }
        expiryTimer?.invalidate()
        expiryTimer = nil
        controller.close { [weak self] in
            guard let self else { return }
            self.activeAlert = nil
            let queued = self.pendingAlerts
            self.pendingAlerts = []
            self.present(queued)
        }
    }

    // MARK: - Actions

    @objc private func testAlert() {
        showAlert(for: .sample())
    }

    /// Debug: write calendars + upcoming meetings to a file so we can verify the
    /// Outlook data is being read. Triggered by the --dump launch flag.
    private func dumpCalendars(granted: Bool) {
        var out = "Calendar access granted: \(granted)\n"
        out += "Authorization status: \(EKEventStore.authorizationStatus(for: .event).rawValue)\n\n"

        // EKSourceType: 0=local 1=exchange 2=calDAV 3=mobileMe 4=subscribed 5=birthdays
        let sources = calendar.store.sources
        out += "ACCOUNT SOURCES (\(sources.count)):\n"
        for s in sources {
            let eventCals = s.calendars(for: .event)
            out += "  • \(s.title)  [sourceType: \(s.sourceType.rawValue), eventCalendars: \(eventCals.count)]\n"
        }

        let cals = calendar.store.calendars(for: .event)
        out += "\nCALENDARS (\(cals.count)):\n"
        for c in cals {
            out += "  • \(c.title)  [source: \(c.source.title), calType: \(c.type.rawValue)]\n"
        }

        let now = Date()
        let meetings = calendar.meetings(
            from: now.addingTimeInterval(-3600),
            to: now.addingTimeInterval(7 * 24 * 3600),
            onlyWithAttendeesOrLinks: false)
        let f = DateFormatter()
        f.dateFormat = "EEE MMM d, HH:mm"
        out += "\nUPCOMING MEETINGS next 7 days (\(meetings.count)):\n"
        for m in meetings.prefix(20) {
            let attendees = "attendees:?"
            out += "  • \(f.string(from: m.start))  \(m.title)  [\(m.calendarTitle)]  join=\(m.joinURL != nil ? "yes" : "no")  \(attendees)\n"
        }

        // Raw events (before any filtering) with *your* response, to debug why an
        // invite did or didn't alert.
        let names: [EKParticipantStatus: String] = [
            .unknown: "unknown", .pending: "pending(no response)", .accepted: "accepted",
            .declined: "declined", .tentative: "tentative", .delegated: "delegated",
            .completed: "completed", .inProcess: "inProcess",
        ]
        let raw = calendar.store.events(matching: calendar.store.predicateForEvents(
            withStart: now.addingTimeInterval(-36 * 3600),
            end: now.addingTimeInterval(36 * 3600),
            calendars: nil)).filter { !$0.isAllDay }.sorted { $0.startDate < $1.startDate }
        out += "\nRAW EVENTS -36h…+36h (\(raw.count)):\n"
        for e in raw {
            let mine = calendar.myResponse(e).map { names[$0] ?? "?" } ?? "n/a (not an attendee)"
            let org = e.organizer?.isCurrentUser == true ? " ORGANIZER" : ""
            out += "  • \(f.string(from: e.startDate))  \(e.title ?? "?")  [\(e.calendar?.title ?? "")]  me=\(mine)\(org)  status=\(e.status.rawValue)  attendees=\(e.attendees?.count ?? 0)\n"
        }

        let path = (NSHomeDirectory() as NSString).appendingPathComponent(".meetingreminder-dump.txt")
        try? out.write(toFile: path, atomically: true, encoding: .utf8)
        NSLog("MeetingReminder dump written to \(path)")
    }

    @objc private func setLead(_ sender: NSMenuItem) {
        if let minutes = sender.representedObject as? Int {
            AppSettings.shared.leadMinutes = minutes
        }
        refreshMenu()
    }

    @objc private func toggleFullScreen() {
        AppSettings.shared.fullScreenTakeover.toggle()
        refreshMenu()
    }

    @objc private func toggleOnlyMeetings() {
        AppSettings.shared.onlyWithAttendeesOrLinks.toggle()
        refreshMenu()
    }

    @objc private func toggleOnlyAccepted() {
        AppSettings.shared.onlyAccepted.toggle()
        refreshMenu()
    }

    @objc private func togglePlaySound() {
        AppSettings.shared.playSound.toggle()
        refreshMenu()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSLog("Launch-at-login toggle failed: \(error)")
        }
        refreshMenu()
    }

    @objc private func openPrivacySettings() {
        calendar.requestAccess { [weak self] granted in
            guard let self else { return }
            if granted {
                self.monitor.start()
                self.updateStatusIcon()
                self.refreshMenu()
            } else if let url = URL(string:
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
