import Foundation
import SQLite3

/// Collects the time on the user's iPhone and iPad from the copy that macOS keeps when Screen Time is shared across devices.
@MainActor
final class PhoneUsage: ObservableObject {
    enum Status: Equatable { case off, needsAccess, noDevices, done(Date) }

    struct Device: Identifiable, Equatable {
        let id: String
        var name: String
        var lastUsed: Date?
    }

    typealias AppInfo = (name: String, genre: String)

    /// The App Store's answer about an app. Without a name, it is asked again the next day.
    private struct Known: Codable { var name: String?, genre: String?, asked: Date }

    @Published var isOn: Bool {
        didSet {
            defaults.set(isOn, forKey: "tracksPhone")
            if isOn { Task { await refresh() } } else { status = .off }
        }
    }
    @Published private(set) var status = Status.off
    @Published private(set) var devices: [Device] = []

    private let library: URL
    private let others: OtherDevices
    private let defaults: UserDefaults
    private let lookup: (String) async -> AppInfo?
    /// The App Store allows about 20 requests a minute.
    private static let lookupsPerRefresh = 15
    /// By the Mac's app ID.
    private var known: [String: Known]
    /// Size and date of the files at the last refresh, per folder.
    private var seen: [String: [String]] = [:]
    private var isRefreshing = false

    init(
        library: URL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0], others: OtherDevices,
        defaults: UserDefaults = .standard, lookup: @escaping (String) async -> AppInfo? = PhoneUsage.appStore
    ) {
        (self.library, self.others, self.defaults, self.lookup) = (library, others, defaults, lookup)
        isOn = defaults.bool(forKey: "tracksPhone")
        known = defaults.data(forKey: "phoneApps").flatMap { try? JSONDecoder().decode([String: Known].self, from: $0) } ?? [:]
    }

    /// Hashed like `NotionSync.thisMac`, so the real ID stays private.
    nonisolated static func deviceID(_ folder: String) -> String {
        String(NotionSync.hash(Data("trackapp \(folder)".utf8)).prefix(12))
    }

    func rename(_ id: String, to name: String) {
        let name = NotionSync.deviceName(name)
        guard !name.isEmpty else { return }
        others.rename(id, to: name)
        if let index = devices.firstIndex(where: { $0.id == id }) { devices[index].name = name }
    }

    func refresh(now: Date = Date()) async {
        guard isOn, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let library = library, seen = seen
        let result = await Task.detached { Result { try PhoneFiles.read(library, unlessSeen: seen) } }.value
        guard isOn else { return }
        guard case .success(let phones) = result else {
            status = .needsAccess
            return
        }
        // All waiting happens before the saved days are read, so a sync can't change them in between.
        let names = await askForNames(phones.flatMap { $0.visits ?? [] }, now: now)
        guard isOn else { return }
        devices = phones.map { phone in
            let id = Self.deviceID(phone.folder), name = NotionSync.deviceName(phone.name)
            let last = phone.visits.map { $0.map(\.end).max().map { Date(timeIntervalSince1970: TimeInterval($0)) } }
            return Device(id: id, name: others.names[id] ?? (name.isEmpty ? "iPhone" : name),
                          lastUsed: last ?? devices.first { $0.id == id }?.lastUsed)
        }
        for (phone, device) in zip(phones, devices) {
            others.collected.insert(device.id)
            let read = PhoneVisits.byDay(PhoneVisits.cleaned(phone.visits ?? []))
            for day in Set(read.keys).union(names.isNew ? others.savedDays(of: device.id) : []).sorted() {
                others.add(read[day] ?? [], day, of: device.id, name: device.name, apps: apps)
            }
            // Read the files again next time if there are more apps to ask for.
            self.seen[phone.folder] = names.isComplete ? phone.files : nil
        }
        status = devices.isEmpty ? .noDevices : .done(now)
    }

    // MARK: - App names

    /// Name and category of the apps the App Store knows.
    private var apps: [String: OtherDevices.AppInfo] {
        known.reduce(into: [:]) { apps, app in
            guard let name = app.value.name else { return }
            let declared = switch app.value.genre {
            case "Social Networking": "public.app-category.social-networking"
            case "Developer Tools": "public.app-category.developer-tools"
            default: String?.none
            }
            apps[app.key] = (name, AppCategory.guess(bundleID: app.key, declared: declared))
        }
    }

    /// Asks for apps without a name, the most used first.
    private func askForNames(_ visits: [Visit], now: Date) async -> (isNew: Bool, isComplete: Bool) {
        let missing = visits.reduce(into: [String: Int]()) { $0[$1.app, default: 0] += $1.seconds }.filter { app, _ in
            guard let known = known[PhoneVisits.macID(app)] else { return true }
            return known.name == nil && now.timeIntervalSince(known.asked) > 86_400
        }
        var isNew = false
        for (app, _) in missing.sorted(by: { ($0.value, $0.key) > ($1.value, $1.key) }).prefix(Self.lookupsPerRefresh) {
            let answer = await lookup(app)
            known[PhoneVisits.macID(app)] = Known(name: answer?.name, genre: answer?.genre, asked: now)
            if answer != nil { isNew = true }
        }
        if !missing.isEmpty { defaults.set(try? JSONEncoder().encode(known), forKey: "phoneApps") }
        return (isNew, missing.count <= Self.lookupsPerRefresh)
    }

    /// Sends only the app's ID.
    nonisolated static func appStore(_ app: String) async -> AppInfo? {
        struct Answer: Decodable {
            struct App: Decodable { let trackName: String, primaryGenreName: String }
            let results: [App]
        }
        var url = URLComponents(string: "https://itunes.apple.com/lookup")!
        url.queryItems = [URLQueryItem(name: "bundleId", value: app),
                          URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US")]
        guard let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url.url!, timeoutInterval: 10)),
              let found = (try? JSONDecoder().decode(Answer.self, from: data))?.results.first else { return nil }
        return (found.trackName, found.primaryGenreName)
    }
}

/// Reads macOS's files. Never changes them.
private enum PhoneFiles {
    struct Phone {
        let folder: String, name: String, files: [String]
        /// Nil if no file changed.
        let visits: [Visit]?
    }

    /// Throws only when macOS doesn't allow it.
    static func read(_ library: URL, unlessSeen seen: [String: [String]]) throws -> [Phone] {
        let remote = library.appendingPathComponent("Biome/streams/restricted/App.InFocus/remote")
        let folders = try contents(remote).filter(\.hasDirectoryPath)
        guard !folders.isEmpty else { return [] }
        let peers = try peers(library.appendingPathComponent("Biome/sync/sync.db"), including: Set(folders.map(\.lastPathComponent)))
        return try folders.compactMap { folder in
            let id = folder.lastPathComponent
            // 2 is iOS and iPadOS.
            guard let peer = peers[id], peer.platform == 2 else { return nil }
            let numbered = try contents(folder).compactMap { file in
                file.lastPathComponent.allSatisfy { "0"..."9" ~= $0 } ? UInt64(file.lastPathComponent).map { ($0, file) } : nil
            }.sorted { $0.0 < $1.0 }.map(\.1)
            let files = numbered.map { file in
                let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                return "\(file.lastPathComponent) \(values?.fileSize ?? 0) \(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
            }
            guard files != seen[id] else { return Phone(folder: id, name: peer.name, files: files, visits: nil) }
            let events = try numbered.flatMap { SegmentFile.records(try data($0)).compactMap(FocusEvent.init) }
            return Phone(folder: id, name: peer.name, files: files, visits: PhoneVisits.visits(events))
        }
    }

    private static func contents(_ folder: URL) throws -> [URL] {
        try allowed([]) {
            try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey])
        }
    }

    private static func data(_ file: URL) throws -> Data { try allowed(Data()) { try Data(contentsOf: file) } }

    /// A file that is gone counts as empty. One that macOS doesn't let TrackApp read throws.
    private static func allowed<T>(_ empty: T, _ read: () throws -> T) throws -> T {
        do {
            return try read()
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            throw error
        } catch {
            return empty
        }
    }

    private typealias Peers = [String: (name: String, platform: Int)]

    private static func peers(_ database: URL, including folders: Set<String>) throws -> Peers {
        _ = try allowed(nil) { try FileHandle(forReadingFrom: database).close() as Void? }
        // Immutable, so SQLite creates no files next to Apple's. That ignores the newest changes.
        let peers = query("\(database.absoluteString)?mode=ro&immutable=1")
        guard !folders.isSubset(of: Set(peers.keys)) else { return peers }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: copy) }
        try? FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
        for suffix in ["", "-wal"] {
            try? FileManager.default.copyItem(atPath: database.path + suffix, toPath: copy.appendingPathComponent("sync.db").path + suffix)
        }
        return peers.merging(query(copy.appendingPathComponent("sync.db").absoluteString)) { $1 }
    }

    private static func query(_ uri: String) -> Peers {
        var database: OpaquePointer?, statement: OpaquePointer?, peers: Peers = [:]
        defer {
            sqlite3_finalize(statement)
            sqlite3_close(database)
        }
        guard sqlite3_open_v2(uri, &database, SQLITE_OPEN_READWRITE | SQLITE_OPEN_URI, nil) == SQLITE_OK,
              sqlite3_prepare_v2(database, "SELECT device_identifier, name, platform FROM DevicePeer", -1, &statement, nil) == SQLITE_OK
        else { return [:] }
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = sqlite3_column_text(statement, 0) else { continue }
            peers[String(cString: id)] = (sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? "",
                                          Int(sqlite3_column_int(statement, 2)))
        }
        return peers
    }
}
