import Cocoa

// Manual NSApplication bootstrap so we can run as a menu-bar (accessory) app
// with no Dock icon and full control over our floating alert windows.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
