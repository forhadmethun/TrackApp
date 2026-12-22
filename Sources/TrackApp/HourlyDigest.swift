import Foundation

/// Says when the hourly digest is due: once, in the first minute of an hour.
struct HourlyDigest {
    private var lastHour: Int

    init(now: Date) {
        lastHour = Calendar.current.component(.hour, from: now)
    }

    mutating func isDue(now: Date) -> Bool {
        let time = Calendar.current.dateComponents([.hour, .minute], from: now)
        guard let hour = time.hour, hour != lastHour else { return false }
        lastHour = hour
        // Later than minute 0 means the Mac slept through the start of the hour.
        return time.minute == 0
    }
}
