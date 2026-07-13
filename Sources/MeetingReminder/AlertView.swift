import SwiftUI

/// Full-screen takeover backdrop: dims the entire display and (on the primary
/// screen) centers the alert card. On secondary displays `card` is nil so they
/// just dim.
struct TakeoverContent: View {
    let card: AlertView?
    var cardSize: NSSize = NSSize(width: 640, height: 380)

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.black.opacity(0.80))
                .ignoresSafeArea()
            if let card {
                card
                    .frame(width: cardSize.width, height: cardSize.height)
                    .shadow(color: .black.opacity(0.5), radius: 40, y: 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The big, in-your-face alert content. Hosted inside a floating borderless window.
struct AlertView: View {
    let meeting: Meeting
    let snoozeMinutes: Int
    let prep: String?
    let onJoin: () -> Void
    let onSnooze: () -> Void
    let onDismiss: () -> Void

    private let accent = Brand.green

    var body: some View {
        // Re-render every second to keep the countdown live.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            body(now: context.date)
        }
    }

    private func body(now: Date) -> some View {
        let remaining = meeting.start.timeIntervalSince(now)

        return VStack(alignment: .leading, spacing: 18) {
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
                Text(timeRange)
                if let location = meeting.location {
                    Text("•").opacity(0.5)
                    Image(systemName: "mappin.and.ellipse")
                    Text(location).lineLimit(1)
                }
            }
            .font(.system(size: 15))
            .foregroundStyle(.white.opacity(0.75))

            if let prep, !prep.isEmpty {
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
                    Button(action: onJoin) {
                        Label("Join now", systemImage: "video.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    .background(accent, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.white)
                }

                Button(action: onSnooze) {
                    Text("Snooze \(snoozeMinutes)m")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.white)

                Button(action: onDismiss) {
                    Text("Dismiss")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.white)
            }
        }
        .padding(32)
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

    private var timeRange: String {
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
