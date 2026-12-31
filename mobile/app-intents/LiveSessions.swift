import Foundation

/// An app was opened, or the one in front was closed. Shortcuts doesn't tell which app a close belongs to.
struct AppEvent: Codable, Equatable {
    var app: String?
    /// Seconds since 1970.
    var time: Double
    /// Seconds the iPhone has been awake since it started. The clock stops while it sleeps.
    var awake: Double?
}

struct LiveSession: Equatable {
    var app: String
    var start: Double
    var end: Double
    var isOpen: Bool
}

/// Longest time one visit counts. Locking the iPhone sends no close, so a close can come hours late.
private let longestVisit = 1800.0
/// The close of one app can arrive just after the opening of the next.
private let lateClose = 2.0

func sessions(_ events: [AppEvent], now: Double) -> [LiveSession] {
    var all: [LiveSession] = []
    /// The opening of the running app.
    var opening: AppEvent?
    /// An app ran before the running one, so its close can still arrive.
    var closeCanBeLate = false
    for event in events.sorted(by: { $0.time < $1.time }) {
        if event.app == nil, closeCanBeLate, let opening, event.time - opening.time <= lateClose {
            closeCanBeLate = false
            continue
        }
        if let opening {
            var length = min(event.time - opening.time, longestVisit)
            // A negative difference means the iPhone restarted in between.
            if let from = opening.awake, let to = event.awake, to >= from { length = min(length, to - from) }
            all[all.count - 1].end = opening.time + length
            all[all.count - 1].isOpen = false
        }
        closeCanBeLate = opening != nil
        opening = event.app == nil ? nil : event
        if let app = event.app {
            all.append(LiveSession(app: app, start: event.time, end: event.time, isOpen: true))
        }
    }
    if let last = all.indices.last, all[last].isOpen {
        all[last].end = max(all[last].start, min(now, all[last].start + longestVisit))
    }
    return all
}

func todaySeconds(_ events: [AppEvent], app: String, now: Double) -> Double {
    let midnight = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: now)).timeIntervalSince1970
    return sessions(events, now: now).filter { $0.app == app }.reduce(0) { $0 + max(0, $1.end - max($1.start, midnight)) }
}

func todayText(app: String, seconds: Double) -> String {
    let minutes = Int(seconds) / 60
    let time = minutes < 60 ? "\(minutes)m" : String(format: "%dh %02dm", minutes / 60, minutes % 60)
    return "\(app): \(time) today on this iPhone"
}

struct LaterBanner: Equatable {
    /// Seconds from now.
    var after: Double
    var text: String
}

private let bannerInterval = 300.0

/// The banners to show while the running app stays open.
func laterBanners(_ events: [AppEvent], now: Double) -> [LaterBanner] {
    guard let running = sessions(events, now: now).last, running.isOpen else { return [] }
    // Nothing can stop them while the iPhone is locked, so they end with the visit limit.
    return stride(from: bannerInterval, through: longestVisit, by: bannerInterval).compactMap { elapsed in
        let time = running.start + elapsed
        guard time > now else { return nil }
        let seconds = todaySeconds(events + [AppEvent(app: nil, time: time)], app: running.app, now: time)
        return LaterBanner(after: time - now, text: todayText(app: running.app, seconds: seconds))
    }
}

/// Keeps a week. The Mac's exact history arrives within hours.
func adding(_ event: AppEvent, to events: [AppEvent]) -> [AppEvent] {
    events.filter { $0.time > event.time - 7 * 86_400 } + [event]
}
