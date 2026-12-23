import Foundation

/// One stretch of time in an app. Times are whole seconds since 1970.
struct Visit: Codable, Equatable {
    let app: String
    let start: Int
    var end: Int
    /// Host and path of the open tab, for browsers the user turned on.
    var link: String?
    /// Name of the other device it comes from. Nil for this Mac.
    var device: String?

    var seconds: Int { end - start }

    /// Local hour (0 to 23) to seconds.
    var hours: [Int: Int] {
        var hours: [Int: Int] = [:], time = start
        while time < end {
            let date = Date(timeIntervalSince1970: TimeInterval(time)), calendar = Calendar.current
            let next = calendar.dateInterval(of: .hour, for: date).map { Int($0.end.timeIntervalSince1970) } ?? end
            hours[calendar.component(.hour, from: date), default: 0] += min(next, end) - time
            time = min(next, end)
        }
        return hours
    }
}
