import Foundation

/// The events of the last week, in a file. An actor, because a close and the next opening can arrive together.
actor EventLog {
    static let shared = EventLog()

    private let file = URL.applicationSupportDirectory.appending(path: "live-events.json")

    func events() -> [AppEvent] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([AppEvent].self, from: data)) ?? []
    }

    func add(_ event: AppEvent) throws -> [AppEvent] {
        let events = adding(event, to: events())
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(events).write(to: file, options: .atomic)
        Banners.plan(laterBanners(events, now: Date.now.timeIntervalSince1970))
        return events
    }
}
