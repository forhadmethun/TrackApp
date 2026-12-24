import Foundation

/// An app was opened, or the one in front was closed. Shortcuts doesn't tell which app a close belongs to.
struct AppEvent: Codable, Equatable {
    var app: String?
    /// Seconds since 1970.
    var time: Double
}

struct LiveSession: Equatable {
    var app: String
    var start: Double
    var end: Double
    var isOpen: Bool
}

/// Longest time that counts when no close arrived.
private let longestWithoutClose = 1800.0
/// The close of one app can arrive just after the opening of the next.
private let lateClose = 2.0

func sessions(_ events: [AppEvent], now: Double) -> [LiveSession] {
    var all: [LiveSession] = []
    /// The session before the running one, while its close can still arrive.
    var unconfirmed: Int?
    func end(_ index: Int, at time: Double, isConfirmed: Bool) {
        let start = all[index].start
        all[index].end = isConfirmed ? time : min(time, start + longestWithoutClose)
        all[index].isOpen = false
    }
    for event in events.sorted(by: { $0.time < $1.time }) {
        let running = all.indices.last.flatMap { all[$0].isOpen ? $0 : nil }
        if let app = event.app {
            if let running { end(running, at: event.time, isConfirmed: false) }
            unconfirmed = running
            all.append(LiveSession(app: app, start: event.time, end: event.time, isOpen: true))
        } else if let running {
            if let before = unconfirmed, event.time - all[running].start <= lateClose {
                end(before, at: all[running].start, isConfirmed: true)
            } else {
                end(running, at: event.time, isConfirmed: true)
            }
            unconfirmed = nil
        }
    }
    if let last = all.indices.last, all[last].isOpen {
        all[last].end = max(all[last].start, min(now, all[last].start + longestWithoutClose))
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
private let longestWithBanners = 7200.0

/// The banners to show while the running app stays open.
func laterBanners(_ events: [AppEvent], now: Double) -> [LaterBanner] {
    guard let running = sessions(events, now: now).last, running.isOpen else { return [] }
    // Without any close, nothing would stop the banners after leaving the app.
    let longest = events.contains { $0.app == nil } ? longestWithBanners : longestWithoutClose
    return stride(from: bannerInterval, through: longest, by: bannerInterval).compactMap { elapsed in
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
