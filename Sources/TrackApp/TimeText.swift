import Foundation

enum TimeText {
    /// "1:24:07" and "05:12", or "1h 24m" and "5m" without seconds.
    static func clock(_ time: TimeInterval, seconds showsSeconds: Bool) -> String {
        guard showsSeconds else { return short(time) }
        let total = Int(time), h = total / 3600, m = total % 3600 / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    /// "1h 24m" or "5m".
    static func short(_ time: TimeInterval) -> String {
        let total = Int(time), h = total / 3600, m = total % 3600 / 60
        return h > 0 ? String(format: "%dh %02dm", h, m) : "\(m)m"
    }

    /// Like `short`, but "45s" under a minute.
    static func brief(_ seconds: Int) -> String {
        seconds < 60 ? "\(seconds)s" : short(TimeInterval(seconds))
    }

    /// "9:41 AM" or "09:41", as the region writes it.
    static func time(_ secondsSince1970: Int) -> String {
        Date(timeIntervalSince1970: TimeInterval(secondsSince1970)).formatted(date: .omitted, time: .shortened)
    }

    /// "9 AM" or "09", as the region writes it. Hour 24 is midnight.
    static func hour(_ hour: Int) -> String {
        // A fixed winter day, so a clock change can't shift the label.
        let date = Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: hour % 24))!
        return date.formatted(.dateTime.hour())
    }
}
