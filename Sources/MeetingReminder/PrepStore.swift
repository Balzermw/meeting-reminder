import Foundation

/// Reads cached meeting-prep rundowns that Claude generates (in an interactive
/// session where the M365/OneNote/etc. connectors are available) and writes to
/// ~/.meetingreminder/prep.json. The app just displays them — it does not
/// generate prep itself.
///
/// File format (JSON array):
/// [
///   { "match": "weekly sync", "date": "2026-01-15", "body": "…plain text…" },
///   { "match": "1:1", "body": "…" }
/// ]
/// `match` is a case-insensitive substring of the meeting title; `date`
/// (yyyy-MM-dd, optional) further scopes it to one day.
struct PrepEntry: Decodable {
    let match: String
    let date: String?
    let body: String
}

enum PrepStore {
    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".meetingreminder")
            .appendingPathComponent("prep.json")
    }

    /// Returns the prep body for a meeting, if a matching entry exists.
    static func prep(for meeting: Meeting) -> String? {
        guard let data = try? Data(contentsOf: fileURL),
              let entries = try? JSONDecoder().decode([PrepEntry].self, from: data)
        else { return nil }

        let title = meeting.title.lowercased()
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let meetingDay = df.string(from: meeting.start)

        for entry in entries where title.contains(entry.match.lowercased()) {
            if let date = entry.date, date != meetingDay { continue }
            return entry.body
        }
        return nil
    }
}
