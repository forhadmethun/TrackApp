import Foundation

/// Turns what macOS recorded about a phone into visits.
enum PhoneVisits {
    /// Seconds from 1970 to 2001.
    private static let epoch = 978_307_200
    /// In front, but not used, like the home screen, the lock screen and Control Center.
    private static let ignored: Set<String> = [
        "com.apple.SleepLockScreen", "com.apple.control-center", "com.apple.ClockAngel", "com.apple.PosterBoard",
        "com.apple.CarPlaySplashScreen", "com.apple.ContinuityCaptureShieldUI",
    ]
    /// Seconds after which a visit needs its own end. When a phone is switched off, the next app can come hours later.
    private static let longest = 3 * 3600

    private static func isIgnored(_ app: String) -> Bool {
        ignored.contains(app) || app.lowercased().hasPrefix("com.apple.springboard")
    }

    /// Phone apps that have another ID on the Mac, so both count as one app.
    private static let macIDs = [
        "com.apple.mobilesafari": "com.apple.Safari", "com.google.chrome.ios": "com.google.Chrome",
        "com.apple.mobilemail": "com.apple.mail", "com.apple.InCallService": "com.apple.mobilephone", "com.apple.facetime": "com.apple.FaceTime",
        "com.tinyspeck.chatlyio": "com.tinyspeck.slackmacgap", "com.microsoft.Office.Outlook": "com.microsoft.Outlook",
        "com.microsoft.skype.teams": "com.microsoft.teams2", "us.zoom.videomeetings": "us.zoom.xos",
        "com.brave.ios.browser": "com.brave.Browser", "com.anthropic.claude": "com.anthropic.claudefordesktop",
    ]

    static func macID(_ app: String) -> String { macIDs[app] ?? app }

    /// Without system screens, and with the Mac's IDs.
    static func cleaned(_ visits: [Visit]) -> [Visit] {
        visits.filter { !isIgnored($0.app) }.map { Visit(app: macID($0.app), start: $0.start, end: $0.end, link: $0.link) }
    }

    /// An app that is still open gives no visit yet, because its end is not known.
    static func visits(_ events: [FocusEvent]) -> [Visit] {
        var visits: [Visit] = [], open: FocusEvent?
        for event in events {
            guard let current = open else {
                if event.gained { open = event }
                continue
            }
            // Coming to the front twice keeps the first start, and another app can't end this one by leaving.
            guard event.gained != (event.app == current.app) else { continue }
            let start = Int(current.time) + epoch, end = Int(event.time) + epoch
            let isEndKnown = !event.gained || end - start <= longest
            if end > start, isEndKnown, !isIgnored(current.app) { visits.append(Visit(app: current.app, start: start, end: end)) }
            open = event.gained ? event : nil
        }
        return visits
    }

    /// Overlapping visits of an app become one: once macOS deletes a visit's first record, the visit seems to start later.
    static func union(_ a: [Visit], _ b: [Visit]) -> [Visit] {
        var union: [Visit] = []
        for (_, visits) in Dictionary(grouping: a + b, by: \.app) {
            var merged: [Visit] = []
            for visit in visits.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
                if let last = merged.last, visit.start < last.end {
                    merged[merged.count - 1].end = max(last.end, visit.end)
                } else {
                    merged.append(visit)
                }
            }
            union += merged
        }
        return union.sorted { ($0.start, $0.app) < ($1.start, $1.app) }
    }

    /// The parts of `visits` that `covered` doesn't have for the same app.
    static func without(_ visits: [Visit], _ covered: [Visit]) -> [Visit] {
        covered.reduce(visits) { visits, covered in
            visits.flatMap { visit -> [Visit] in
                guard visit.app == covered.app, covered.start < visit.end, covered.end > visit.start else { return [visit] }
                return [(visit.start, covered.start), (covered.end, visit.end)].filter { $0 < $1 }
                    .map { Visit(app: visit.app, start: $0, end: $1, link: visit.link) }
            }
        }
    }

    /// Day (yyyy-MM-dd) to its visits, split at local midnight.
    static func byDay(_ visits: [Visit]) -> [String: [Visit]] {
        var days: [String: [Visit]] = [:]
        for visit in visits {
            var start = visit.start
            while start < visit.end {
                let date = Date(timeIntervalSince1970: TimeInterval(start))
                let midnight = Calendar.current.dateInterval(of: .day, for: date).map { Int($0.end.timeIntervalSince1970) } ?? visit.end
                let end = min(midnight, visit.end)
                days[DataStore.dayString(for: date), default: []].append(Visit(app: visit.app, start: start, end: end, link: visit.link))
                start = end
            }
        }
        return days
    }
}
