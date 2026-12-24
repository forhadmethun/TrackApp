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
/// Also holds the days of the phones that this Mac collects itself.
@MainActor
final class OtherDevices: ObservableObject {
    /// Device ID to name.
    @Published private(set) var names: [String: String] = [:]
    /// Categories chosen on the device that has the app, for apps this Mac doesn't have.
    private(set) var categories: [String: AppCategory] = [:]
    /// Devices whose time this Mac collects and sends. They stay when Notion is disconnected.
    var collected: Set<String> {
        didSet { if collected != oldValue { defaults.set(collected.sorted(), forKey: "collectedDevices") } }
    }

    typealias AppInfo = (name: String, category: AppCategory)

    private let folder: URL
    private var namesFile: JSONFile<[String: String]>
    private var days: [String: DeviceDay?] = [:]
    private var links: [String: LinkHours] = [:]
    private let defaults: UserDefaults

    init(
        folder: URL = DataStore.defaultURL.deletingLastPathComponent().appendingPathComponent("devices", isDirectory: true),
        defaults: UserDefaults = .standard
    ) {
        (self.folder, self.defaults) = (folder, defaults)
        collected = Set(defaults.stringArray(forKey: "collectedDevices") ?? [])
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

    /// The saved days (yyyy-MM-dd) of a device, the newest first.
    func savedDays(of device: String) -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent(device).path)) ?? []
        return files.filter { $0.wholeMatch(of: #/\d{4}-\d{2}-\d{2}\.json/#) != nil }.map { String($0.prefix(10)) }.sorted(by: >)
    }

    /// Adds visits to a day of a collected device. Saved time never shrinks, because macOS deletes its older records.
    func add(_ visits: [Visit], _ day: String, of device: String, name: String, apps info: [String: AppInfo]) {
        let old = self.day(day, of: device)
        let saved = PhoneVisits.cleaned(old?.visits ?? [])
        // After a change of time zone, a visit can belong to another day than the one it is saved under.
        let around = [-1, 1].flatMap { PhoneVisits.cleaned(self.day(Self.day(day, plus: $0), of: device)?.visits ?? []) }
        let merged = PhoneVisits.union(saved, PhoneVisits.without(visits, around))
        guard old != nil || !merged.isEmpty else { return }
        var value = old ?? DeviceDay(device: name, apps: [:], visits: [])
        if merged != old?.visits {
            value.visits = merged
            value.apps = Dictionary(grouping: merged, by: \.app).reduce(into: [:]) { apps, app in
                let known = old?.apps[app.key]
                apps[app.key] = DeviceDay.App(
                    name: known?.name ?? Self.shortName(app.key), seconds: app.value.reduce(0) { $0 + $1.seconds },
                    hours: app.value.reduce(into: [:]) { $0.merge($1.hours, uniquingKeysWith: +) },
                    category: known?.category ?? AppCategory.guess(bundleID: app.key, declared: nil))
            }
        }
        value.device = name
        for (id, app) in info where value.apps[id] != nil {
            value.apps[id]?.name = app.name
            value.apps[id]?.category = app.category
        }
        save(value, day, of: device)
    }

    /// Stands in for the name of an app that the App Store doesn't know.
    static func shortName(_ app: String) -> String { app.split(separator: ".").last.map(String.init) ?? app }

    private static func day(_ day: String, plus days: Int) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return day }
        // Noon, so a clock change can't shift the day.
        let noon = DateComponents(year: parts[0], month: parts[1], day: parts[2] + days, hour: 12)
        return Calendar.current.date(from: noon).map { DataStore.dayString(for: $0) } ?? day
    }

    func rename(_ device: String, to name: String) {
        for day in savedDays(of: device) {
            guard var value = self.day(day, of: device) else { continue }
            value.device = name
            save(value, day, of: device)
        }
        names[device] = name
        saveNames()
    }

    /// Forgets the devices that came from Notion.
    func clear() {
        for device in names.keys where !collected.contains(device) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(device))
        }
        names = names.filter { collected.contains($0.key) }
        (days, links, categories) = ([:], [:], [:])
        saveNames()
    }

    private func saveNames() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        namesFile.save(names)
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
