# Meeting Reminder

A local macOS **menu-bar app** that gives you a big, hard-to-ignore heads-up before
your meetings start — inspired by full-screen "in your face" reminder apps. It reads
your meetings from the native **macOS Calendar** (EventKit), so any account you've
added under *System Settings → Internet Accounts* (iCloud, Exchange/Microsoft 365,
Google, CalDAV…) is supported. Everything stays on your Mac — no cloud service, no login.

## Features
- 🖥️ **Full-screen takeover** alert that dims every display and centers the meeting
  card — or a lighter **floating window** mode (menu toggle).
- ⏱️ Live countdown, meeting title/time/location, and a **Join** button that
  auto-detects Teams / Zoom / Google Meet / Webex links.
- 🔕 **Focus-safe:** the alert is a non-activating panel — it never steals keyboard/
  mouse focus (plays nicely with software KVMs like Synergy).
- ⚙️ Configurable lead time, snooze, sound, "only real meetings" filter, launch-at-login.
- 📋 Optional **prep rundown**: if a cached prep file exists for a meeting, it's shown
  right inside the alert (see below).

## Requirements
- macOS 14+ (built on macOS 26, Swift 6)
- A calendar account added in **System Settings → Internet Accounts** with Calendars enabled

## Build & run
```sh
./build.sh
open "build/MeetingReminder.app"
```
On first launch, click **Allow** on the Calendar-access prompt. A 🔔 icon appears in
the menu bar. Use **Test Alert** in the menu to preview.

## Optional: prep rundowns
The app can display a prep note inside a meeting's alert. It does **not** generate
prep itself — it reads a JSON file you (or a script/assistant with access to your
data) write to `~/.meetingreminder/prep.json`:

```json
[
  { "match": "weekly sync", "date": "2026-01-15", "body": "Agenda…\n• point one\n• point two" },
  { "match": "1:1", "body": "Talking points…" }
]
```
`match` is a case-insensitive substring of the meeting title; `date` (yyyy-MM-dd,
optional) scopes it to one day. When a meeting matches, its `body` renders in a
scrollable **✨ Prep** section of the alert.

## Project layout
- `Sources/MeetingReminder/`
  - `CalendarManager.swift` — EventKit access & filtering
  - `MeetingMonitor.swift` — polling / fire / snooze logic
  - `Meeting.swift` — event model + join-link parsing
  - `AlertWindowController.swift` + `AlertView.swift` — the floating / takeover alert
  - `PrepStore.swift` — reads cached prep rundowns
  - `AppDelegate.swift` — menu-bar UI and wiring
- `build.sh` — compiles (SPM) and wraps it into a signed `.app` bundle

## License
MIT — see [LICENSE](LICENSE).
