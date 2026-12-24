import CryptoKit
import Foundation
import IOKit

/// Copies this Mac's days to two tables in Notion, and the other devices' days to this Mac.
///
/// "TrackApp Days" has one row per device and day, with everything the other devices need.
/// "TrackApp Usage" has one row per app and website activity, for reading in Notion. TrackApp never reads it.
/// Each device writes only its own rows, so there are no conflicts. Macs that collect the same phone
/// add its visits up, so they end with the same row.
@MainActor
final class NotionSync: ObservableObject {
    struct Config: Codable, Equatable {
        var page: String
        var device: String
        var includesWebsites: Bool
        var usageTable: String
        var daysTable: String
    }

    enum Status: Equatable { case waiting, syncing(rowsLeft: Int), done(Date), failed(String) }

    private struct State: Codable {
        struct Sent: Codable { var page: String, hash: String }
        /// Row key to what Notion has.
        var rows: [String: Sent] = [:]
        /// Last edit seen of the other devices' rows, by Notion's clock.
        var fetchedUntil: Date?
    }

    private struct Row {
        let key: String
        let table: String
        let properties: [String: Any]
        let hash: String
    }

    @Published private(set) var config: Config?
    @Published private(set) var status = Status.waiting

    private let store: DataStore
    private let others: OtherDevices
    private let categories: CategoryStore
    private let activities: ActivityStore
    private let deviceID: String
    private let tokens: TokenStore
    private let defaults: UserDefaults
    private let makeClient: @MainActor (String) -> NotionClient
    private var client: NotionClient?
    private var stateFile: JSONFile<State>
    private var state: State
    private var running: Task<Void, Never>?
    /// Older days change only with settings, so they are checked once per launch and on "Sync Now".
    private var needsAllDays = true

    init(
        store: DataStore, others: OtherDevices, categories: CategoryStore, activities: ActivityStore,
        deviceID: String = NotionSync.thisMac, tokens: TokenStore = .keychain, defaults: UserDefaults = .standard,
        stateURL: URL = DataStore.defaultURL.deletingLastPathComponent().appendingPathComponent("sync-state.json"),
        makeClient: @escaping @MainActor (String) -> NotionClient = { NotionClient(token: $0) }
    ) {
        (self.store, self.others, self.categories, self.activities) = (store, others, categories, activities)
        (self.deviceID, self.tokens, self.defaults, self.makeClient) = (deviceID, tokens, defaults, makeClient)
        stateFile = JSONFile(url: stateURL)
        state = stateFile.load() ?? State()
        config = defaults.data(forKey: "notionSync").flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
    }

    /// The same after reinstalling, so a fresh install finds its old rows. Hashed, so the hardware ID stays private.
    nonisolated static let thisMac: String = {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(service) }
        let id = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String
        return String(hash(Data("trackapp \(id ?? Host.current().localizedName ?? "")".utf8)).prefix(12))
    }()

    // MARK: - Connecting

    /// Checks the token and page, then finds or creates the tables.
    func connect(token: String, page link: String, device: String, includesWebsites: Bool) async throws {
        guard let page = Self.pageID(from: link) else {
            throw NotionError(status: 0, message: "this is not a link to a page")
        }
        let client = makeClient(token)
        var tables: [String: String] = [:], cursor = ""
        repeat {
            let children = try await client.call("GET", "blocks/\(page)/children?page_size=100\(cursor)")
            for block in children["results"] as? [[String: Any]] ?? [] {
                guard let title = (block["child_database"] as? [String: Any])?["title"] as? String,
                      Self.columns[title] != nil, let id = block["id"] as? String else { continue }
                tables[title] = Self.table(in: try await client.call("GET", "databases/\(id)"))
            }
            cursor = (children["next_cursor"] as? String).map { "&start_cursor=\($0)" } ?? ""
        } while !cursor.isEmpty
        for (title, columns) in Self.columns where tables[title] == nil {
            tables[title] = Self.table(in: try await client.call("POST", "databases", [
                "parent": ["type": "page_id", "page_id": page], "title": Self.text(title),
                "initial_data_source": ["properties": columns],
            ]))
        }
        guard let usage = tables["TrackApp Usage"], let days = tables["TrackApp Days"] else {
            throw NotionError(status: 0, message: "the tables could not be created")
        }
        running?.cancel()
        await running?.value
        try tokens.save(token)
        let name = Self.deviceName(device)
        if config?.daysTable != days {
            state = State()
            others.clear()
        }
        self.client = client
        needsAllDays = true
        save(Config(page: link, device: name.isEmpty ? "Mac" : name, includesWebsites: includesWebsites,
                    usageTable: usage, daysTable: days))
    }

    /// Forgets the token and the other devices on this Mac. Notion keeps its rows.
    func disconnect() async {
        running?.cancel()
        await running?.value
        tokens.delete()
        client = nil
        state = State()
        stateFile.save(state)
        others.clear()
        save(nil)
        status = .waiting
    }

    private func save(_ config: Config?) {
        self.config = config
        defaults.set(config.flatMap { try? JSONEncoder().encode($0) }, forKey: "notionSync")
    }

    /// Names go into a Notion select, which allows no commas.
    static func deviceName(_ name: String) -> String {
        String(name.replacingOccurrences(of: ",", with: " ").trimmingCharacters(in: .whitespaces).prefix(50))
    }

    static func pageID(from link: String) -> String? {
        let last = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines))?.path.split(separator: "/").last ?? ""
        let id = last.replacingOccurrences(of: "-", with: "").suffix(32).lowercased()
        return id.count == 32 && id.allSatisfy(\.isHexDigit) ? id : nil
    }

    private static func table(in database: [String: Any]) -> String? {
        (database["data_sources"] as? [[String: Any]])?.first?["id"] as? String
    }

    // MARK: - Syncing

    /// Waits for a sync that is already running instead of starting another.
    func sync(allDays: Bool = false) async {
        if allDays { needsAllDays = true }
        if running == nil, config != nil {
            running = Task {
                await run()
                running = nil
            }
        }
        await running?.value
    }

    private func run() async {
        guard let config else { return }
        if client == nil { client = tokens.read().map(makeClient) }
        guard let client else {
            status = .failed("The token is missing from the Keychain. Connect again.")
            return
        }
        status = .syncing(rowsLeft: 0)
        do {
            // First, because it is quick and the first upload is not.
            try await fetch(client, config)
            try await upload(client, config)
            status = .done(Date())
        } catch {
            if Task.isCancelled { return }
            status = .failed(error.localizedDescription)
        }
        stateFile.save(state)
    }

    private func fetch(_ client: NotionClient, _ config: Config) async throws {
        var body: [String: Any] = ["sorts": [["timestamp": "last_edited_time", "direction": "ascending"]]]
        if let seen = state.fetchedUntil {
            // Notion rounds edit times to the minute.
            body["filter"] = ["timestamp": "last_edited_time",
                              "last_edited_time": ["on_or_after": (seen - 120).formatted(.iso8601)]]
        }
        try await client.query(config.daysTable, body) { row in
            if Task.isCancelled { return }
            if let edited = (row["last_edited_time"] as? String).flatMap(Self.date) {
                state.fetchedUntil = max(edited, state.fetchedUntil ?? edited)
            }
            // Both parts become a file path, so accept only what TrackApp writes.
            let key = Self.plainText(row, "Key").split(separator: "|").map(String.init)
            guard key.count == 2, key[0].wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil,
                  key[1].wholeMatch(of: #/[0-9a-f]{12}/#) != nil, key[1] != deviceID,
                  let day = DeviceDay(packed: Self.plainText(row, "Data")) else { return }
            if others.collected.contains(key[1]) {
                add(day, key[0], of: key[1])
            } else {
                others.save(day, key[0], of: key[1])
            }
        }
    }

    /// Adds what Notion has about a phone to what this Mac collected.
    private func add(_ day: DeviceDay, _ date: String, of device: String) {
        let local = others.day(date, of: device)
        let unknown = day.apps.reduce(into: [String: OtherDevices.AppInfo]()) { apps, app in
            let id = PhoneVisits.macID(app.key)
            if let name = local?.apps[id]?.name, name != OtherDevices.shortName(id) { return }
            apps[id] = (app.value.name, app.value.category)
        }
        others.add(PhoneVisits.cleaned(day.visits), date, of: device, name: others.names[device] ?? day.device, apps: unknown)
    }

    private func upload(_ client: NotionClient, _ config: Config) async throws {
        let all = needsAllDays
        let days = all ? store.days.keys.sorted(by: >) : store.days.keys.sorted(by: >).prefix(2).map { $0 }
        var rows = days.flatMap { self.rows(for: $0, deviceID, deviceDay($0, config), config) }
        var checked = Set(days.map { "\($0)|\(deviceID)" })
        for device in others.collected.sorted() {
            let saved = others.savedDays(of: device), recent = Set(saved.prefix(7))
            // A phone's time arrives late, and turning it on adds weeks at once.
            for day in saved where all || recent.contains(day) || state.rows["\(day)|\(device)"] == nil {
                guard var value = others.day(day, of: device) else { continue }
                for id in value.apps.keys { value.apps[id]?.category = categories.category(for: id) }
                rows += self.rows(for: day, device, value, config)
                checked.insert("\(day)|\(device)")
            }
        }
        let wanted = Set(rows.map(\.key))
        var changed = rows.filter { state.rows[$0.key]?.hash != $0.hash }

        // A row can exist without us knowing its ID, after a lost reply or a fresh install.
        for table in [config.daysTable, config.usageTable] {
            let unknown = changed.filter { $0.table == table && state.rows[$0.key] == nil }.map(\.key)
            for start in stride(from: 0, to: unknown.count, by: 50) {
                let keys = unknown[start..<min(start + 50, unknown.count)]
                let filter = ["or": keys.map { ["property": "Key", "title": ["equals": $0]] }]
                try await client.query(table, ["filter": filter]) { row in
                    guard let id = row["id"] as? String else { return }
                    state.rows[Self.plainText(row, "Key")] = State.Sent(page: id, hash: "")
                }
            }
        }
        while let row = changed.first {
            try Task.checkCancellation()
            status = .syncing(rowsLeft: changed.count)
            if let page = state.rows[row.key]?.page {
                do {
                    try await client.call("PATCH", "pages/\(page)", ["properties": row.properties])
                    state.rows[row.key]?.hash = row.hash
                } catch let error as NotionError where error.isGone {
                    // Deleted in Notion. Create it again at the next sync.
                    state.rows[row.key] = nil
                }
            } else {
                let page = try await client.call("POST", "pages", [
                    "parent": ["type": "data_source_id", "data_source_id": row.table], "properties": row.properties,
                ])
                if let id = page["id"] as? String { state.rows[row.key] = State.Sent(page: id, hash: row.hash) }
            }
            changed.removeFirst()
        }
        // Rows of these days that no longer have time, for example after a reset or a renamed activity.
        for (key, sent) in state.rows where !wanted.contains(key) && checked.contains(String(key.prefix(23))) {
            do {
                try await client.call("PATCH", "pages/\(sent.page)", ["in_trash": true])
            } catch let error as NotionError where error.isGone {}
            state.rows[key] = nil
        }
        if all { needsAllDays = false }
    }

    // MARK: - Rows

    func deviceDay(_ day: String, _ config: Config) -> DeviceDay {
        let apps = (store.days[day] ?? [:]).reduce(into: [String: DeviceDay.App]()) { apps, record in
            apps[record.key] = DeviceDay.App(
                name: record.value.appName, seconds: Int(record.value.seconds.rounded()),
                hours: record.value.hours ?? [:], category: categories.category(for: record.key))
        }
        let visits = store.visits(on: day).map { visit in
            var visit = visit
            visit.link = config.includesWebsites ? visit.link.map { ActivityStore.code(activities.activity(for: $0)) } : nil
            return visit
        }
        return DeviceDay(device: config.device, apps: apps, visits: visits)
    }

    private func rows(for day: String, _ device: String, _ value: DeviceDay, _ config: Config) -> [Row] {
        var value = value, packed = value.packed
        if packed.count > 100 * 2000 {
            value.visits = []
            packed = value.packed
        }
        let key = "\(day)|\(device)"
        func row(_ key: String, _ table: String, seconds: Int, hash: Data, _ extra: [String: Any]) -> Row {
            let common: [String: Any] = [
                "Key": ["title": Self.text(key)], "Day": ["date": ["start": day]], "Device": ["select": ["name": value.device]],
                "Hours": ["number": (Double(seconds) / 36).rounded() / 100],
            ]
            return Row(key: key, table: table, properties: common.merging(extra) { $1 }, hash: Self.hash(hash))
        }
        func usage(_ key: String, app: String, activity: String, _ category: AppCategory, _ seconds: Int) -> Row {
            // Whole minutes, so a row changes at most once a minute.
            let minutes = seconds / 60
            return row(key, config.usageTable, seconds: minutes * 60,
                       hash: Data("\(value.device)|\(app)|\(activity)|\(category)|\(minutes)".utf8), [
                "Type": ["select": ["name": activity.isEmpty ? "App" : "Website"]],
                "App": ["rich_text": Self.text(app)], "Activity": ["rich_text": Self.text(activity)],
                "Category": ["select": ["name": category.name]], "Minutes": ["number": minutes],
            ])
        }

        // Always there, also without time, so a reset reaches the other devices.
        var rows = [row(key, config.daysTable, seconds: value.seconds, hash: value.json,
                        ["Data": ["rich_text": Self.text(packed)]])]
        for (id, app) in value.apps where app.seconds >= 60 {
            rows.append(usage("\(key)|\(id)", app: app.name, activity: "", app.category, app.seconds))
            var perActivity: [Activity: Int] = [:]
            for visit in value.visits where visit.app == id {
                if let link = visit.link { perActivity[activities.activity(for: link), default: 0] += visit.seconds }
            }
            for (activity, seconds) in perActivity where seconds >= 60 {
                rows.append(usage("\(key)|\(id)|\(activity.category)|\(activity.name)", app: app.name,
                                  activity: activity.name, activity.category, seconds))
            }
        }
        return rows
    }

    private static let columns: [String: [String: Any]] = {
        let common: [String: Any] = ["Key": ["title": [:]], "Day": ["date": [:]], "Device": ["select": [:]], "Hours": ["number": [:]]]
        return [
            "TrackApp Days": common.merging(["Data": ["rich_text": [:]]]) { $1 },
            "TrackApp Usage": common.merging([
                "Type": ["select": [:]], "App": ["rich_text": [:]], "Activity": ["rich_text": [:]],
                "Category": ["select": [:]], "Minutes": ["number": [:]],
            ]) { $1 },
        ]
    }()

    /// Notion's text value, in parts of at most 2,000 characters.
    private static func text(_ string: String) -> [[String: Any]] {
        var rest = Substring(string), parts: [[String: Any]] = []
        while !rest.isEmpty {
            parts.append(["type": "text", "text": ["content": String(rest.prefix(2000))]])
            rest = rest.dropFirst(2000)
        }
        return parts
    }

    private static func plainText(_ row: [String: Any], _ column: String) -> String {
        let value = (row["properties"] as? [String: Any])?[column] as? [String: Any]
        return ((value?["title"] ?? value?["rich_text"]) as? [[String: Any]] ?? [])
            .compactMap { $0["plain_text"] as? String }.joined()
    }

    private static func date(_ string: String) -> Date? {
        try? Date(string, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    nonisolated static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
