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
}
