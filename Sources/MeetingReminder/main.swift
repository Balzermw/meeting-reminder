import Cocoa

// Only one copy may run: a second instance has its own alert state and would
// show every meeting's alert a second time. (`open` already reuses a running
// copy; this catches Launch-at-Login + a manual launch of the binary, etc.)
if let bundleID = Bundle.main.bundleIdentifier {
    let me = ProcessInfo.processInfo.processIdentifier
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { $0.processIdentifier != me }
    if !others.isEmpty { exit(0) }
}

// Manual NSApplication bootstrap so we can run as a menu-bar (accessory) app
// with no Dock icon and full control over our floating alert windows.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
