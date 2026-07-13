// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MeetingReminder",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MeetingReminder",
            path: "Sources/MeetingReminder"
        )
    ],
    // Language mode 5: this is a small, entirely main-thread app; we don't need
    // Swift 6 strict-concurrency checking fighting EventKit's callback APIs.
    swiftLanguageModes: [.v5]
)
