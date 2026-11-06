import AppKit
import SwiftUI
import Combine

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

/// Owns the alert panel(s) — either one floating panel or, in takeover mode, a
/// full-screen dimmer on every display. One window shows every meeting that is
/// currently alerting (`group`); meetings can be added to / removed from it while
/// it is on screen.
final class AlertWindowController {
    let group: AlertGroup
    private var panels: [AlertPanel] = []
    private let presentation = AlertPresentation()
    private let floating: Bool
    private var groupObserver: AnyCancellable?

    private var closing = false
    /// The window is animating out (or gone); new meetings need a fresh window.
    var isClosing: Bool { closing }

    private static let enterDelay: TimeInterval = 0.05
    private static let exitDuration: TimeInterval = 0.26

    // Just above the menu bar / Dock, but far below the screen-saver level, which
    // interferes with system input routing.
    private static let takeoverLevel = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)

    init(items: [AlertGroup.Item],
         snoozeMinutes: Int,
         fullScreen: Bool,
         onJoin: @escaping (Meeting) -> Void,
         onSnooze: @escaping (Meeting) -> Void,
         onDismiss: @escaping (Meeting) -> Void,
         onDismissAll: @escaping () -> Void) {
        self.group = AlertGroup(items)
        self.floating = !fullScreen

        let card = AlertView(
            group: group,
            snoozeMinutes: snoozeMinutes,
            onJoin: onJoin,
            onSnooze: onSnooze,
            onDismiss: onDismiss,
            onDismissAll: onDismissAll,
            presentation: presentation)

        if fullScreen {
            buildTakeover(card: card, onEscape: onDismissAll)
        } else {
            buildFloating(card: card, onEscape: onDismissAll)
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

    private func buildFloating(card: AlertView, onEscape: @escaping () -> Void) {
        let size = AlertLayout.cardSize(for: group.items)
        var origin = NSPoint.zero
        if let f = (NSScreen.main ?? NSScreen.screens.first)?.frame {
            origin = NSPoint(x: f.midX - size.width / 2, y: f.midY - size.height / 2)
        }
        let panel = makePanel(frame: NSRect(origin: origin, size: size))
        panel.contentView = ClickThroughHostingView(rootView: card)
        panel.onEscape = onEscape
        // The window shadow is only recomputed on demand, so it's switched on once
        // the enter animation settles and off as the exit begins (see show/close).
        panel.hasShadow = false
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panels = [panel]

        // The floating window is the card, so it grows/shrinks with the meeting list.
        groupObserver = group.$items.dropFirst().sink { [weak self] items in
            self?.resizeFloating(for: items)
        }
    }

    private func resizeFloating(for items: [AlertGroup.Item]) {
        guard let panel = panels.first, !closing else { return }
        let size = AlertLayout.cardSize(for: items)
        guard panel.frame.size != size else { return }
        let f = panel.frame
        panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2,
                              width: size.width, height: size.height),
                       display: true)
        if panel.hasShadow { panel.invalidateShadow() }
    }

    // MARK: - Full-screen takeover

    private func buildTakeover(card: AlertView, onEscape: @escaping () -> Void) {
        let cardScreen = NSScreen.main ?? NSScreen.screens.first
        for screen in NSScreen.screens {
            let isCardScreen = (screen.frame == cardScreen?.frame)
            let panel = makePanel(frame: screen.frame)
            panel.setFrame(screen.frame, display: true)
            panel.contentView = ClickThroughHostingView(
                rootView: TakeoverContent(card: isCardScreen ? card : nil,
                                          group: group,
                                          presentation: presentation))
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
        // Flip to "visible" a beat later so SwiftUI has rendered the hidden state
        // first — otherwise the enter animation would be skipped.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.enterDelay) { [self] in
            guard !closing else { return }
            presentation.phase = .visible
        }
        if floating {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.enterDelay + 0.5) { [self] in
                guard !closing else { return }
                for panel in panels {
                    panel.hasShadow = true
                    panel.invalidateShadow()
                }
            }
        }
    }

    /// Plays the exit animation, then removes the windows and calls `completion`.
    func close(completion: (() -> Void)? = nil) {
        guard !closing else { return }
        closing = true
        groupObserver = nil
        for panel in panels { panel.hasShadow = false }
        presentation.phase = .dismissing
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.exitDuration) { [self] in
            for panel in panels { panel.orderOut(nil) }
            panels = []
            completion?()
        }
    }
}
