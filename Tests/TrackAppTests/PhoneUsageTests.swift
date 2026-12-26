import SQLite3
import XCTest
@testable import TrackApp

@MainActor
final class PhoneUsageTests: XCTestCase {
    private var folder: URL!
    private var defaults: UserDefaults!
    private var others: OtherDevices!
    private var asked: [String] = []
    private var answers: [String: (name: String, genre: String)] = [:]
    private let phone = "00000000-0000-0000-0000-00000000000A"
    private let day = "2026-12-23"

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defaults = UserDefaults(suiteName: folder.lastPathComponent)
        others = OtherDevices(folder: folder.appendingPathComponent("devices"), defaults: defaults)
    }

    override func tearDown() async throws {
        unsetenv("TZ")
        NSTimeZone.resetSystemTimeZone()
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: remote.path)
        try? FileManager.default.removeItem(at: folder)
        UserDefaults().removePersistentDomain(forName: folder.lastPathComponent)
    }

    // MARK: Finding devices

    func testOnlyPhonesAndTabletsCount() async throws {
        try peers([(phone, "My Phone", 2), ("mac", "Other Mac", 4), ("tv", "TV", 5)])
        for device in [phone, "mac", "tv", "unknown"] { try write([("a", 0, 60)], device) }
        let usage = await refreshed()
        XCTAssertEqual(usage.devices.map(\.name), ["My Phone"])
        XCTAssertEqual(others.names, [id: "My Phone"])
        XCTAssertEqual(usage.devices[0].lastUsed, Date(timeIntervalSince1970: Double(at(60))))
        guard case .done = usage.status else { return XCTFail("\(usage.status)") }
    }

    func testADeviceOnlyInTheNewestChangesIsFound() async throws {
        let database = try openPeers()
        defer { sqlite3_close(database) }
        run(database, "PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0;")
        run(database, "INSERT INTO DevicePeer VALUES ('\(phone)', 'My Phone', 2)")
        try write([("a", 0, 60)])
        let usage = await refreshed()
        XCTAssertEqual(usage.devices.map(\.name), ["My Phone"])
    }

    func testAMissingPermissionIsNotTheSameAsNoDevices() async throws {
        let empty = await refreshed()
        XCTAssertEqual(empty.status, .noDevices)
        try FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        let still = await refreshed()
        XCTAssertEqual(still.status, .noDevices)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: remote.path)
        let blocked = await refreshed()
        XCTAssertEqual(blocked.status, .needsAccess)
    }

    func testSwitchedOffItReadsNothing() async throws {
        try peers([(phone, "My Phone", 2)])
        try write([("a", 0, 60)])
        let usage = make()
        await usage.refresh()
        XCTAssertEqual(usage.status, .off)
        XCTAssertEqual(others.names, [:])
        XCTAssertEqual(asked, [])
    }

    func testNames() async throws {
        try peers([(phone, "", 2)])
        try write([("a", 0, 60)])
        let usage = await refreshed()
        XCTAssertEqual(usage.devices.map(\.name), ["iPhone"])
        usage.rename(id, to: " Red, phone ")
        XCTAssertEqual(others.day(day, of: id)?.device, "Red  phone")
        try write([("a", 0, 60), ("b", 60, 90)])
        await usage.refresh()
        XCTAssertEqual(usage.devices.map(\.name), ["Red  phone"])
        XCTAssertEqual(others.day(day, of: id)?.device, "Red  phone")
        let relaunched = await refreshed()
        XCTAssertEqual(relaunched.devices.map(\.name), ["Red  phone"])
    }

    // MARK: Saving

    func testADayHoldsVisitsAndTotals() async throws {
        answers = ["com.google.chrome.ios": ("Google Chrome", "Utilities"), "social": ("Social", "Social Networking")]
        try peers([(phone, "My Phone", 2)])
        try write([("com.google.chrome.ios", 0, 90), ("social", 90, 100), ("net.example.thing", 100, 130)])
        _ = await refreshed()
        let saved = try XCTUnwrap(others.day(day, of: id))
        XCTAssertEqual(saved.apps, [
            "com.google.Chrome": .init(name: "Google Chrome", seconds: 90, hours: [10: 90], category: .browsing),
            "social": .init(name: "Social", seconds: 10, hours: [10: 10], category: .communication),
            "net.example.thing": .init(name: "thing", seconds: 30, hours: [10: 30], category: .other),
        ])
        XCTAssertEqual(saved.visits.map(\.app), ["com.google.Chrome", "social", "net.example.thing"])
        XCTAssertEqual(Set(asked), ["com.google.chrome.ios", "social", "net.example.thing"])
    }

    func testEachAppIsAskedForOnceADay() async throws {
        try peers([(phone, "My Phone", 2)])
        try write([("known", 0, 60), ("unknown", 60, 90)])
        answers = ["known": ("Known", "Developer Tools")]
        let usage = await refreshed()
        try write([("known", 0, 60), ("unknown", 60, 95)])
        await usage.refresh()
        XCTAssertEqual(asked.sorted(), ["known", "unknown"])
        answers["unknown"] = ("Found", "Developer Tools")
        try write([("known", 86_400, 86_460), ("unknown", 86_460, 86_500)])
        await usage.refresh(now: Date() + 90_000)
        XCTAssertEqual(asked.sorted(), ["known", "unknown", "unknown"])
        // Days from before the answer get the name too.
        XCTAssertEqual(others.day(day, of: id)?.apps["unknown"]?.name, "Found")
        XCTAssertEqual(others.day(day, of: id)?.apps["unknown"]?.category, .coding)
        XCTAssertEqual(others.day(day, of: id)?.apps["unknown"]?.seconds, 35)
    }

    func testManyNewAppsAreAskedForInParts() async throws {
        try peers([(phone, "My Phone", 2)])
        try write((0..<20).map { ("app\($0)", $0 * 10, $0 * 10 + 10) })
        let usage = await refreshed()
        XCTAssertEqual(asked.count, 15)
        await usage.refresh()
        XCTAssertEqual(Set(asked).count, 20)
    }

    func testSavedVisitsOutliveTheRecords() async throws {
        try peers([(phone, "My Phone", 2)])
        try write([("a", 0, 60), ("b", 60, 90)])
        let usage = await refreshed()
        try write([("b", 70, 90), ("c", 100, 110)])
        await usage.refresh()
        XCTAssertEqual(others.day(day, of: id)?.visits, [visit("a", 0, 60), visit("b", 60, 90), visit("c", 100, 110)])
    }

    func testAnotherTimeZoneSavesNothingTwice() async throws {
        try peers([(phone, "My Phone", 2)])
        for (first, second) in [("Asia/Dhaka", "America/New_York"), ("America/New_York", "Asia/Dhaka")] {
            useTimeZone(first)
            try? FileManager.default.removeItem(at: folder.appendingPathComponent("devices"))
            others = OtherDevices(folder: folder.appendingPathComponent("devices"), defaults: defaults)
            XCTAssertEqual(DataStore.dayString(for: Date(timeIntervalSince1970: 1_798_063_200)), first == "Asia/Dhaka" ? "2026-12-24" : "2026-12-23")
            // One hour each, all day long, so one is over midnight in both zones.
            try write((0..<40).map { ("a\($0 % 3)", $0 * 3600 + 1800, $0 * 3600 + 5400) })
            _ = await refreshed()
            XCTAssertEqual(total(), 40 * 3600, first)
            let before = others.savedDays(of: id).map { others.day($0, of: id) }
            useTimeZone(second)
            _ = await refreshed()
            XCTAssertEqual(total(), 40 * 3600, second)
            XCTAssertEqual(others.savedDays(of: id).map { others.day($0, of: id) }, before)
        }
    }

    func testAPairAddedLaterDoesNotCountTwice() async throws {
        try peers([(phone, "My Phone", 2)])
        // Saved by a version that didn't know this pair.
        others.collected = [id]
        others.save(DeviceDay(device: "My Phone", apps: ["com.apple.mobilesafari": .init(name: "Safari", seconds: 60, hours: [10: 60], category: .other)],
                              visits: [visit("com.apple.mobilesafari", 0, 60)]), day, of: id)
        try write([("com.apple.mobilesafari", 0, 60)])
        _ = await refreshed()
        XCTAssertEqual(others.day(day, of: id)?.visits, [visit("com.apple.Safari", 0, 60)])
        XCTAssertEqual(others.day(day, of: id)?.apps.mapValues(\.seconds), ["com.apple.Safari": 60])
    }

    func testUnchangedFilesAreNotReadAgain() async throws {
        try peers([(phone, "My Phone", 2)])
        try write([("a", 0, 60)])
        let usage = await refreshed()
        others.save(DeviceDay(device: "My Phone", apps: [:], visits: []), day, of: id)
        await usage.refresh()
        XCTAssertEqual(others.day(day, of: id)?.visits, [])
    }

    /// macOS writes into these files without changing their size or date.
    func testNoticesNewDataWhenSizeAndDateStayTheSame() async throws {
        func sizes() throws -> [Int?] {
            try ["99", "100"].map { name in
                let file = remote.appendingPathComponent(phone).appendingPathComponent(name).path
                try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_800_000_000)], ofItemAtPath: file)
                return try FileManager.default.attributesOfItem(atPath: file)[.size] as? Int
            }
        }
        try peers([(phone, "My Phone", 2)])
        try write([("a", 0, 60)])
        let before = try sizes()
        let usage = await refreshed()
        try write([("a", 0, 90)])
        XCTAssertEqual(try sizes(), before)
        await usage.refresh()
        XCTAssertEqual(total(), 90)
    }

    // MARK: Helpers

    private var remote: URL { folder.appendingPathComponent("Biome/streams/restricted/App.InFocus/remote") }
    private var id: String { PhoneUsage.deviceID(phone) }

    private func useTimeZone(_ name: String) {
        setenv("TZ", name, 1)
        NSTimeZone.resetSystemTimeZone()
    }

    /// Seconds after 10 AM.
    private func at(_ seconds: Int) -> Int {
        Int(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 10))!.timeIntervalSince1970) + seconds
    }

    private func visit(_ app: String, _ start: Int, _ end: Int) -> Visit { Visit(app: app, start: at(start), end: at(end)) }

    private func total() -> Int { others.savedDays(of: id).compactMap { others.day($0, of: id)?.seconds }.reduce(0, +) }

    private func make() -> PhoneUsage {
        PhoneUsage(library: folder, others: others, defaults: defaults) { app in
            await MainActor.run { self.asked.append(app); return self.answers[app] }
        }
    }

    private func refreshed() async -> PhoneUsage {
        defaults.set(true, forKey: "tracksPhone")
        let usage = make()
        await usage.refresh()
        return usage
    }

    private func write(_ visits: [(app: String, start: Int, end: Int)], _ device: String? = nil) throws {
        let folder = remote.appendingPathComponent(device ?? phone)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("tombstone"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appendingPathComponent("lock"))
        let events = visits.flatMap { visit in
            [(visit.start, true), (visit.end, false)].map { time, gained in
                FakeSegment.Entry(data: FakeSegment.event(visit.app, Double(at(time) - 978_307_200), gained: gained))
            }
        }
        // Two files, whose names sort differently as text.
        try FakeSegment.version1(Array(events.prefix(1))).write(to: folder.appendingPathComponent("99"))
        try FakeSegment.version2(Array(events.dropFirst())).write(to: folder.appendingPathComponent("100"))
    }

    private func openPeers() throws -> OpaquePointer? {
        let sync = folder.appendingPathComponent("Biome/sync")
        try FileManager.default.createDirectory(at: sync, withIntermediateDirectories: true)
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(sync.appendingPathComponent("sync.db").path, &database), SQLITE_OK)
        run(database, "CREATE TABLE DevicePeer (device_identifier TEXT, name TEXT, platform INTEGER)")
        return database
    }

    private func run(_ database: OpaquePointer?, _ sql: String) {
        XCTAssertEqual(sqlite3_exec(database, sql, nil, nil, nil), SQLITE_OK)
    }

    private func peers(_ peers: [(id: String, name: String, platform: Int)]) throws {
        let database = try openPeers()
        defer { sqlite3_close(database) }
        for peer in peers { run(database, "INSERT INTO DevicePeer VALUES ('\(peer.id)', '\(peer.name)', \(peer.platform))") }
    }
}
