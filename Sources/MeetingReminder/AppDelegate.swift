import Cocoa
import EventKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let calendar = CalendarManager()
    private var monitor: MeetingMonitor!
    private var alertControllers: [String: AlertWindowController] = [:]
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

    private func showAlert(for meeting: Meeting) {
        guard alertControllers[meeting.id] == nil else { return }
        let controller = AlertWindowController(
            meeting: meeting,
            snoozeMinutes: AppSettings.shared.snoozeMinutes,
            prep: PrepStore.prep(for: meeting),
            fullScreen: AppSettings.shared.fullScreenTakeover,
            onJoin: { [weak self] in
                if let url = meeting.joinURL { NSWorkspace.shared.open(url) }
                self?.monitor.markDismissed(meeting.id)
                self?.closeAlert(meeting.id)
            },
            onSnooze: { [weak self] in
                self?.monitor.snooze(meeting.id, minutes: AppSettings.shared.snoozeMinutes)
                self?.closeAlert(meeting.id)
            },
            onDismiss: { [weak self] in
                self?.monitor.markDismissed(meeting.id)
                self?.closeAlert(meeting.id)
            })
        alertControllers[meeting.id] = controller
        controller.show(playSound: AppSettings.shared.playSound)
    }

    private func closeAlert(_ id: String) {
        alertControllers[id]?.close()
        alertControllers[id] = nil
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
