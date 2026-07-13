import AppKit
import SwiftUI

/// A borderless, *non-activating* panel: it floats on top without activating the
/// app or stealing keyboard/mouse focus from whatever you're doing (important for
/// tools like Synergy that forward input between machines). It can still become
/// key once you click it, so Escape works after a click.
final class AlertPanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onEscape?()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// Hosting view that accepts the *first* mouse click even when its window isn't
/// key. Without this, the non-activating panel swallows the first click as a
/// focus request and the alert's buttons never fire.
final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    required init(rootView: Content) { super.init(rootView: rootView) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Owns the alert panel(s) for a single meeting — either one floating panel or,
/// in takeover mode, a full-screen dimmer on every display.
final class AlertWindowController {
    let meeting: Meeting
    private var panels: [AlertPanel] = []

    // Just above the menu bar / Dock, but far below the screen-saver level, which
    // interferes with system input routing.
    private static let takeoverLevel = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)

    init(meeting: Meeting,
         snoozeMinutes: Int,
         prep: String?,
         fullScreen: Bool,
         onJoin: @escaping () -> Void,
         onSnooze: @escaping () -> Void,
         onDismiss: @escaping () -> Void) {
        self.meeting = meeting

        let card = AlertView(
            meeting: meeting,
            snoozeMinutes: snoozeMinutes,
            prep: prep,
            onJoin: onJoin,
            onSnooze: onSnooze,
            onDismiss: onDismiss)

        // A prep rundown needs a taller card to hold the scrollable section.
        let hasPrep = (prep?.isEmpty == false)
        let size = hasPrep ? NSSize(width: 720, height: 620) : NSSize(width: 640, height: 380)

        if fullScreen {
            buildTakeover(card: card, size: size, onEscape: onDismiss)
        } else {
            buildFloating(card: card, size: size, onEscape: onDismiss)
        }
    }

    private func makePanel(frame: NSRect) -> AlertPanel {
        let panel = AlertPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.ignoresMouseEvents = false
        return panel
    }

    // MARK: - Floating panel

    private func buildFloating(card: AlertView, size: NSSize, onEscape: @escaping () -> Void) {
        var origin = NSPoint.zero
        if let f = (NSScreen.main ?? NSScreen.screens.first)?.frame {
            origin = NSPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2)
        }
        let panel = makePanel(frame: NSRect(origin: origin, size: size))
        panel.contentView = NSHostingView(rootView: card)
        panel.onEscape = onEscape
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panels = [panel]
    }

    // MARK: - Full-screen takeover

    private func buildTakeover(card: AlertView, size: NSSize, onEscape: @escaping () -> Void) {
        let cardScreen = NSScreen.main ?? NSScreen.screens.first
        for screen in NSScreen.screens {
            let isCardScreen = (screen.frame == cardScreen?.frame)
            let panel = makePanel(frame: screen.frame)
            panel.setFrame(screen.frame, display: true)
            panel.contentView = NSHostingView(
                rootView: TakeoverContent(card: isCardScreen ? card : nil, cardSize: size))
            panel.onEscape = onEscape
            panel.hasShadow = false
            panel.level = Self.takeoverLevel
            // Card screen first so it ends up frontmost / clickable.
            if isCardScreen { panels.insert(panel, at: 0) } else { panels.append(panel) }
        }
    }

    func show(playSound: Bool) {
        // orderFrontRegardless shows the panel on top WITHOUT activating the app
        // or stealing focus — back-to-front so the card panel is frontmost.
        for panel in panels.reversed() {
            panel.orderFrontRegardless()
        }
        if playSound {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
    }

    func close() {
        for panel in panels { panel.orderOut(nil) }
        panels = []
    }
}
