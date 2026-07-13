import EventKit
import AppKit

/// A calendar event we might alert on, plus a parsed join link.
struct Meeting: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let location: String?
    let joinURL: URL?
    let calendarTitle: String
    let calendarColor: NSColor

    init(id: String, title: String, start: Date, end: Date,
         location: String?, joinURL: URL?, calendarTitle: String, calendarColor: NSColor) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.location = location
        self.joinURL = joinURL
        self.calendarTitle = calendarTitle
        self.calendarColor = calendarColor
    }

    init(event: EKEvent, joinURL: URL?) {
        // Combine the (recurrence-stable) identifier with this occurrence's
        // start time so each occurrence of a recurring meeting alerts once.
        let base = event.eventIdentifier ?? UUID().uuidString
        self.id = base + "@" + String(Int(event.startDate.timeIntervalSince1970))
        self.title = event.title ?? "Untitled meeting"
        self.start = event.startDate
        self.end = event.endDate
        let loc = event.location?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.location = (loc?.isEmpty == false) ? loc : nil
        self.joinURL = joinURL
        self.calendarTitle = event.calendar?.title ?? ""
        if let cg = event.calendar?.cgColor, let c = NSColor(cgColor: cg) {
            self.calendarColor = c
        } else {
            self.calendarColor = .systemBlue
        }
    }

    /// A sample meeting for the "Test Alert" menu command.
    static func sample() -> Meeting {
        let now = Date()
        return Meeting(
            id: "sample-\(Int(now.timeIntervalSince1970))",
            title: "Weekly Team Sync",
            start: now.addingTimeInterval(60),
            end: now.addingTimeInterval(60 * 30),
            location: "Video call",
            joinURL: URL(string: "https://example.com/join/team-sync"),
            calendarTitle: "Calendar",
            calendarColor: .systemGreen
        )
    }
}

/// Extracts the first recognizable video-meeting link from an event's fields.
func extractJoinURL(notes: String?, location: String?, url: URL?) -> URL? {
    let combined = [notes, location, url?.absoluteString]
        .compactMap { $0 }
        .joined(separator: "\n")

    // Well-known platforms, checked in priority order.
    let patterns = [
        #"https://teams\.microsoft\.com/l/meetup-join/[^\s"'<>)]+"#,
        #"https://teams\.microsoft\.com/meet/[^\s"'<>)]+"#,
        #"https://teams\.live\.com/meet/[^\s"'<>)]+"#,
        #"https://[\w.-]*zoom\.us/j/[^\s"'<>)]+"#,
        #"https://[\w.-]*zoom\.us/my/[^\s"'<>)]+"#,
        #"https://meet\.google\.com/[a-z\-]+"#,
        #"https://[\w.-]*webex\.com/[^\s"'<>)]+"#,
    ]
    for p in patterns {
        if let match = firstMatch(p, in: combined), let u = URL(string: cleanURL(match)) {
            return u
        }
    }

    // The event's own URL field, if it's a web link.
    if let u = url, u.scheme?.hasPrefix("http") == true {
        return u
    }

    // Fallback: any https link in the location field.
    if let loc = location, let match = firstMatch(#"https://[^\s"'<>)]+"#, in: loc),
       let u = URL(string: cleanURL(match)) {
        return u
    }
    return nil
}

private func firstMatch(_ pattern: String, in text: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
        return nil
    }
    let range = NSRange(text.startIndex..., in: text)
    guard let m = regex.firstMatch(in: text, range: range),
          let r = Range(m.range, in: text) else { return nil }
    return String(text[r])
}

private func cleanURL(_ s: String) -> String {
    // Trim trailing characters that commonly stick to a pasted URL.
    return s.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:>)\"' "))
}
