import SwiftUI

/// Drives the alert's enter / exit animation. The window controller flips the
/// phase (so the animation starts only once the window is actually on screen);
/// the views just react to it.
final class AlertPresentation: ObservableObject {
    enum Phase { case hidden, visible, dismissing }
    @Published var phase: Phase = .hidden
}

/// The meetings one alert window is showing. Meetings that fire around the same
/// time share a single window (one row each) instead of stacking up as separate
/// full-screen cards that have to be cleared one by one.
final class AlertGroup: ObservableObject {
    struct Item: Identifiable {
        let meeting: Meeting
        let prep: String?
        /// When this meeting's alert gives up and dismisses itself.
        let expiresAt: Date
        var id: String { meeting.id }
    }

    @Published private(set) var items: [Item]

    init(_ items: [Item]) {
        self.items = Self.sorted(items)
    }

    func contains(_ id: String) -> Bool {
        items.contains { $0.id == id }
    }

    func add(_ item: Item) {
        guard !contains(item.id) else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
            items = Self.sorted(items + [item])
        }
    }

    func remove(_ id: String) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) {
            items.removeAll { $0.id == id }
        }
    }

    private static func sorted(_ items: [Item]) -> [Item] {
        items.sorted {
            $0.meeting.start != $1.meeting.start
                ? $0.meeting.start < $1.meeting.start
                : $0.meeting.title < $1.meeting.title
        }
    }
}

/// Card dimensions. One meeting gets the big single card; several get a taller
/// list card that grows with the number of rows (and scrolls past the screen).
enum AlertLayout {
    static let rowHeight: CGFloat = 92
    static let rowSpacing: CGFloat = 10
    /// Everything in the list card that isn't a row: padding, header, the
    /// "Dismiss all" button and the gaps between them.
    static let listChrome: CGFloat = 166

    static func cardSize(for items: [AlertGroup.Item]) -> NSSize {
        guard items.count > 1 else {
            let hasPrep = items.first?.prep?.isEmpty == false
            return hasPrep ? NSSize(width: 720, height: 620) : NSSize(width: 640, height: 380)
        }
        let rows = CGFloat(items.count)
        let wanted = listChrome + rows * rowHeight + (rows - 1) * rowSpacing
        let screenHeight = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.height ?? 900
        return NSSize(width: 780, height: min(wanted, screenHeight - 80))
    }
}

/// Pill-shaped button for the alert. Putting the background *inside* the style
/// (with an explicit `contentShape`) makes the whole pill clickable — with plain
/// styling only the label's text pixels were hittable, which made the alert
/// frustrating to clear. Also gives press feedback: a quick squash + highlight.
struct AlertButtonStyle: ButtonStyle {
    let fill: Color
    /// Smaller, content-width variant used for the per-meeting buttons in a list.
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 10 : 12)
        return configuration.label
            .font(.system(size: compact ? 14 : 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: compact ? nil : CGFloat.infinity)
            .padding(.vertical, compact ? 9 : 12)
            .padding(.horizontal, compact ? 14 : 0)
            .background(fill, in: shape)
            .overlay(shape.fill(.white.opacity(configuration.isPressed ? 0.22 : 0)))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Full-screen takeover backdrop: dims the entire display and (on the primary
/// screen) centers the alert card. On secondary displays `card` is nil so they
/// just dim.
struct TakeoverContent: View {
    let card: AlertView?
    @ObservedObject var group: AlertGroup
    @ObservedObject var presentation: AlertPresentation

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.80))
                .ignoresSafeArea()
                .opacity(presentation.phase == .visible ? 1 : 0)
                .animation(.easeInOut(duration: 0.28), value: presentation.phase)
            if let card {
                card
                    .frame(width: cardSize.width, height: cardSize.height)
                    .shadow(color: .black.opacity(0.5), radius: 40, y: 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cardSize: NSSize { AlertLayout.cardSize(for: group.items) }
}

/// The big, in-your-face alert content. Hosted inside a floating borderless window.
/// Shows a single meeting as one big card, or several as a list with per-meeting
/// buttons plus "Dismiss all".
struct AlertView: View {
    @ObservedObject var group: AlertGroup
    let snoozeMinutes: Int
    let onJoin: (Meeting) -> Void
    let onSnooze: (Meeting) -> Void
    let onDismiss: (Meeting) -> Void
    let onDismissAll: () -> Void
    @ObservedObject var presentation: AlertPresentation

    private let accent = Brand.green

    var body: some View {
        // Re-render every second to keep the countdown live.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Group {
                if group.items.count == 1, let item = group.items.first {
                    singleCard(item, now: context.date)
                } else {
                    listCard(group.items, now: context.date)
                }
            }
        }
        // Enter: spring up from slightly small + low. Exit: quick shrink + fade.
        .scaleEffect(cardScale)
        .offset(y: presentation.phase == .hidden ? 18 : 0)
        .opacity(presentation.phase == .visible ? 1 : 0)
        .animation(
            presentation.phase == .dismissing
                ? .easeIn(duration: 0.22)
                : .spring(response: 0.45, dampingFraction: 0.78),
            value: presentation.phase)
    }

    private var cardScale: CGFloat {
        switch presentation.phase {
        case .hidden: return 0.90
        case .visible: return 1
        case .dismissing: return 0.94
        }
    }

    // MARK: - One meeting

    private func singleCard(_ item: AlertGroup.Item, now: Date) -> some View {
        let meeting = item.meeting
        let remaining = meeting.start.timeIntervalSince(now)

        return card(padding: 32) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(remaining <= 0 ? .white : accent)
                    Text(countdownText(remaining))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(remaining <= 0 ? .white : accent)
                    Spacer()
                    Text(Brand.wordmark)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Brand.green)
                }

                Text(meeting.title)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Image(systemName: "clock")
                    Text(timeRange(meeting))
                    if let location = meeting.location {
                        Text("•").opacity(0.5)
                        Image(systemName: "mappin.and.ellipse")
                        Text(location).lineLimit(1)
                    }
                }
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.75))

                if let prep = item.prep, !prep.isEmpty {
                    Divider().overlay(Brand.green.opacity(0.4))
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                        Text("Prep")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Brand.green)
                    ScrollView {
                        Text(prep)
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.9))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 300)
                }

                Spacer(minLength: 0)

                HStack(spacing: 12) {
                    if meeting.joinURL != nil {
                        Button(action: { onJoin(meeting) }) {
                            Label("Join now", systemImage: "video.fill")
                        }
                        .buttonStyle(AlertButtonStyle(fill: accent))
                    }

                    Button(action: { onSnooze(meeting) }) {
                        Text("Snooze \(snoozeMinutes)m")
                    }
                    .buttonStyle(AlertButtonStyle(fill: .white.opacity(0.14)))

                    Button(action: { onDismiss(meeting) }) {
                        Text("Dismiss")
                    }
                    .buttonStyle(AlertButtonStyle(fill: .white.opacity(0.14)))
                }
            }
        }
    }

    // MARK: - Several meetings

    private func listCard(_ items: [AlertGroup.Item], now: Date) -> some View {
        card(padding: 28) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("\(items.count) meetings")
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                    Spacer()
                    Text(Brand.wordmark)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Brand.green)
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: AlertLayout.rowSpacing) {
                        ForEach(items) { item in
                            row(item.meeting, now: now)
                                .transition(.opacity.combined(with: .scale(scale: 0.95)))
                        }
                    }
                }

                Button(action: onDismissAll) {
                    Text("Dismiss all")
                }
                .buttonStyle(AlertButtonStyle(fill: .white.opacity(0.14)))
            }
        }
    }

    private func row(_ meeting: Meeting, now: Date) -> some View {
        let remaining = meeting.start.timeIntervalSince(now)

        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(meeting.title)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Text(countdownText(remaining))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(remaining <= 0 ? .white : accent)
                    Text("•").opacity(0.5)
                    Text(timeRange(meeting))
                    if let location = meeting.location {
                        Text("•").opacity(0.5)
                        Text(location).lineLimit(1)
                    }
                }
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.75))
            }
            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if meeting.joinURL != nil {
                    Button(action: { onJoin(meeting) }) {
                        Label("Join", systemImage: "video.fill")
                    }
                    .buttonStyle(AlertButtonStyle(fill: accent, compact: true))
                }
                Button(action: { onSnooze(meeting) }) {
                    Text("Snooze \(snoozeMinutes)m")
                }
                .buttonStyle(AlertButtonStyle(fill: .white.opacity(0.14), compact: true))
                Button(action: { onDismiss(meeting) }) {
                    Text("Dismiss")
                }
                .buttonStyle(AlertButtonStyle(fill: .white.opacity(0.14), compact: true))
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .frame(height: AlertLayout.rowHeight)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Shared

    /// The card chrome: gradient background, rounded clip, accent border.
    private func card<Content: View>(padding: CGFloat,
                                     @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(accent.opacity(0.6), lineWidth: 1.5)
            )
    }

    private var background: some View {
        LinearGradient(
            colors: [Brand.darkGreen, Color.black],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        .overlay(alignment: .topTrailing) {
            // A subtle green accent wash.
            RadialGradient(
                colors: [Brand.green.opacity(0.30), .clear],
                center: .topTrailing, startRadius: 0, endRadius: 460)
        }
    }

    private func timeRange(_ meeting: Meeting) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        return "\(f.string(from: meeting.start)) – \(f.string(from: meeting.end))"
    }

    private func countdownText(_ secs: TimeInterval) -> String {
        if secs <= 0 {
            let past = -secs
            if past < 60 { return "Starting now" }
            return "Started \(Int(past / 60)) min ago"
        }
        let totalMinutes = Int(secs) / 60
        let seconds = Int(secs) % 60
        if totalMinutes >= 60 {
            return "in \(totalMinutes / 60)h \(totalMinutes % 60)m"
        }
        return String(format: "in %d:%02d", totalMinutes, seconds)
    }
}
