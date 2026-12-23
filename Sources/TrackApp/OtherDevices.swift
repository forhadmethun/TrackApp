import Foundation

/// One day of one device, as it travels through Notion. Holds no links, only activities.
struct DeviceDay: Codable, Equatable {
    struct App: Codable, Equatable {
        var name: String
        var seconds: Int
        var hours: [Int: Int]
        var category: AppCategory
    }

    /// The name the user gave the device.
    var device: String
    var apps: [String: App]
    /// `link` holds an activity code here, see `ActivityStore.code`.
    var visits: [Visit]

    var seconds: Int { apps.values.reduce(0) { $0 + $1.seconds } }

    var json: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // Only strings, numbers and dictionaries, which always encode.
        return try! encoder.encode(self)
    }

    /// Compressed, because Notion allows 2,000 characters per text and 100 texts.
    var packed: String { (try? (json as NSData).compressed(using: .zlib) as Data)?.base64EncodedString() ?? "" }

    init(device: String, apps: [String: App], visits: [Visit]) {
        self.device = device
        self.apps = apps
        self.visits = visits
    }

    /// Nil for rows that are damaged or written by a newer version.
    init?(packed: String) {
        guard let data = Data(base64Encoded: packed),
              let json = try? (data as NSData).decompressed(using: .zlib) as Data,
              let day = try? JSONDecoder().decode(DeviceDay.self, from: json) else { return nil }
        self = day
    }
}

/// Local copy of what the other devices synced, one file per device and day. Works without internet.
@MainActor
final class OtherDevices: ObservableObject {
    /// Device ID to name.
    @Published private(set) var names: [String: String] = [:]
    /// Categories chosen on the device that has the app, for apps this Mac doesn't have.
    private(set) var categories: [String: AppCategory] = [:]

    private let folder: URL
    private var namesFile: JSONFile<[String: String]>
    private var days: [String: DeviceDay?] = [:]
    private var links: [String: LinkHours] = [:]

    init(folder: URL = DataStore.defaultURL.deletingLastPathComponent().appendingPathComponent("devices", isDirectory: true)) {
        self.folder = folder
        namesFile = JSONFile(url: folder.appendingPathComponent("names.json"))
        names = namesFile.load() ?? [:]
    }

    func day(_ day: String, of device: String) -> DeviceDay? {
        let key = "\(device)/\(day)"
        if let known = days[key] { return known }
        var file = file(key)
        let loaded = file.load()
        remember(loaded, key)
        return loaded
    }

    /// Device name to bundle ID to seconds.
    func seconds(on day: String) -> [String: [String: TimeInterval]] {
        names.reduce(into: [:]) { seconds, device in
            guard let apps = self.day(day, of: device.key)?.apps else { return }
            seconds[device.value, default: [:]].merge(apps.mapValues { TimeInterval($0.seconds) }, uniquingKeysWith: +)
        }
    }

    func linkHours(_ day: String, of device: String) -> LinkHours {
        let key = "\(device)/\(day)"
        if let known = links[key] { return known }
        let hours = DataStore.linkHours(self.day(day, of: device)?.visits ?? [])
        links[key] = hours
        return hours
    }

    func save(_ value: DeviceDay, _ day: String, of device: String) {
        guard value != self.day(day, of: device) else { return }
        let key = "\(device)/\(day)"
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent(device), withIntermediateDirectories: true)
        file(key).save(value)
        remember(value, key)
        if names[device] != value.device {
            names[device] = value.device
            namesFile.save(names)
        } else {
            objectWillChange.send()
        }
    }

    func clear() {
        try? FileManager.default.removeItem(at: folder)
        (names, days, links, categories) = ([:], [:], [:], [:])
    }

    private func file(_ key: String) -> JSONFile<DeviceDay> { JSONFile(url: folder.appendingPathComponent("\(key).json")) }

    private func remember(_ value: DeviceDay?, _ key: String) {
        days[key] = .some(value)
        links[key] = nil
        for (id, app) in value?.apps ?? [:] { categories[id] = app.category }
    }
}

enum DeviceFilter: Hashable { case all, thisMac, other(String) }

/// Saved usage of the chosen devices, added up.
@MainActor
struct DeviceUsage {
    let store: DataStore
    let others: OtherDevices
    var filter = DeviceFilter.all

    var includesThisMac: Bool {
        if case .other = filter { false } else { true }
    }

    var otherIDs: [String] {
        switch filter {
        case .all: others.names.keys.sorted()
        case .thisMac: []
        case .other(let id): [id]
        }
    }

    func otherDays(on day: String) -> [DeviceDay] { otherIDs.compactMap { others.day(day, of: $0) } }

    func records(on day: String) -> [String: UsageRecord] {
        otherDays(on: day).reduce(into: includesThisMac ? store.days[day] ?? [:] : [:]) { records, other in
            for (id, app) in other.apps {
                var record = records[id] ?? UsageRecord(appName: app.name, seconds: 0, hours: nil)
                record.seconds += TimeInterval(app.seconds)
                record.hours = (record.hours ?? [:]).merging(app.hours, uniquingKeysWith: +)
                records[id] = record
            }
        }
    }

    func visits(on day: String) -> [Visit] {
        (includesThisMac ? store.visits(on: day) : []) + Self.visits(otherDays(on: day))
    }

    static func visits(_ days: [DeviceDay]) -> [Visit] {
        days.flatMap { day in
            day.visits.map { visit in
                var visit = visit
                visit.device = day.device
                return visit
            }
        }
    }

    func linkHours(on day: String) -> LinkHours {
        otherIDs.map { others.linkHours(day, of: $0) }.reduce(into: includesThisMac ? store.linkHours(on: day) : [:]) {
            $0.merge($1) { $0.merging($1) { $0.merging($1, uniquingKeysWith: +) } }
        }
    }

    /// Time on more than one device at once, which counts once in a total. Local hour to seconds.
    func overlap(on day: String) -> [Int: Int] { otherIDs.isEmpty ? [:] : Self.overlap(visits(on: day)) }

    static func overlap(_ visits: [Visit]) -> [Int: Int] {
        let events = visits.flatMap { [($0.start, 1), ($0.end, -1)] }.sorted { $0 < $1 }
        var overlap: [Int: Int] = [:], active = 0, last = 0
        for (time, change) in events {
            if active > 1, time > last {
                for (hour, seconds) in Visit(app: "", start: last, end: time).hours {
                    overlap[hour, default: 0] += seconds * (active - 1)
                }
            }
            active += change
            last = time
        }
        return overlap
    }

    func screenSeconds(on day: String) -> TimeInterval {
        records(on: day).values.reduce(0) { $0 + $1.seconds } - TimeInterval(overlap(on: day).values.reduce(0, +))
    }

    /// "This Mac 2h 10m, Work 5h 30m", or nil with one device.
    func split(on day: String, thisMac: TimeInterval) -> String? {
        let others = otherDays(on: day)
        guard includesThisMac, !others.isEmpty else { return nil }
        return (["This Mac \(TimeText.short(thisMac))"] + others.map { "\($0.device) \(TimeText.short(TimeInterval($0.seconds)))" })
            .joined(separator: ", ")
    }
}
