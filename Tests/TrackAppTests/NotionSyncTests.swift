import XCTest
@testable import TrackApp

@MainActor
final class NotionSyncTests: XCTestCase {
    private var folder: URL!
    private var notion: FakeNotion!
    private let page = "https://www.notion.so/me/TrackApp-0123456789abcdef0123456789abcdef?pvs=4"
    private let day = "2026-12-23"

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        notion = FakeNotion()
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    // MARK: Connecting

    func testPageIDFromLinks() {
        let id = "0123456789abcdef0123456789abcdef"
        XCTAssertEqual(NotionSync.pageID(from: page), id)
        XCTAssertEqual(NotionSync.pageID(from: "https://www.notion.so/Cafe-\(id)"), id)
        XCTAssertEqual(NotionSync.pageID(from: " https://app.notion.com/p/01234567-89ab-cdef-0123-456789abcdef "), id)
        XCTAssertNil(NotionSync.pageID(from: "https://www.notion.so/me"))
        XCTAssertNil(NotionSync.pageID(from: ""))
    }

    func testTheSecondMacUsesTheTablesOfTheFirst() async throws {
        _ = try await mac("a", "Personal")
        _ = try await mac("b", "Work")
        XCTAssertEqual(notion.databases.map(\.title).sorted(), ["TrackApp Days", "TrackApp Usage"])
    }

    func testAWrongTokenSaysSoAndSavesNothing() async throws {
        let mac = try make("a")
        do {
            try await mac.sync.connect(token: "bad", page: page, device: "Personal", includesWebsites: true)
            XCTFail("Connected with a wrong token")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Notion doesn't accept this token.")
        }
        XCTAssertNil(mac.sync.config)
        XCTAssertNil(mac.token())
    }

    // MARK: Two Macs

    func testEachMacSeesTheOther() async throws {
        let personal = try await mac("a", "Personal", [day: ["code": 3600, "web": 600]])
        let work = try await mac("b", "Work", [day: ["code": 1800, "chat": 60]])
        await personal.sync.sync()
        await work.sync.sync()
        await personal.sync.sync()
        XCTAssertEqual(DeviceUsage(store: personal.store, others: personal.others).records(on: day).mapValues(\.seconds),
                       ["code": 5400, "web": 600, "chat": 60])
        XCTAssertEqual(DeviceUsage(store: work.store, others: work.others, filter: .other(id("a"))).records(on: day).mapValues(\.seconds),
                       ["code": 3600, "web": 600])
        XCTAssertEqual(personal.others.names, [id("b"): "Work"])
        XCTAssertEqual(DeviceUsage(store: personal.store, others: personal.others).split(on: day, thisMac: 4200),
                       "This Mac 1h 10m, Work 31m")
    }

    func testLaterChangesArriveAndSurviveARelaunch() async throws {
        let personal = try await mac("a", "Personal", [day: ["code": 3600]])
        let work = try await mac("b", "Work")
        await personal.sync.sync()
        await work.sync.sync()
        notion.now += 3600
        try personal.write([day: ["code": 7200]])
        let relaunched = try make("a")
        await relaunched.sync.sync()
        await work.sync.sync()
        XCTAssertEqual(work.others.day(day, of: id("a"))?.apps["code"]?.seconds, 7200)
        XCTAssertEqual(try make("b").others.day(day, of: id("a"))?.apps["code"]?.seconds, 7200)
        XCTAssertEqual(notion.rows("TrackApp Days").count, 1)
    }

    func testLinksStayOnTheMac() async throws {
        let personal = try await mac("a", "Personal", [day: ["web": 900]], visits: [
            Visit(app: "web", start: 1_798_000_000, end: 1_798_000_600, link: "gitlab.com/secret/-/merge_requests/1"),
            Visit(app: "web", start: 1_798_000_600, end: 1_798_000_900, link: "news.com/private-page"),
        ])
        let work = try await mac("b", "Work")
        await personal.sync.sync()
        await work.sync.sync()
        let visits = try XCTUnwrap(work.others.day(day, of: id("a"))).visits
        XCTAssertEqual(visits.compactMap(\.link), ["#coding#Code review", "#browsing#news.com"])
        XCTAssertEqual(work.activities.activity(for: visits[0].link!), Activity(name: "Code review", category: .coding))
        XCTAssertFalse(notion.bodies.contains("secret"))
        XCTAssertFalse(notion.bodies.contains("private-page"))
        XCTAssertEqual(Set(notion.rows("TrackApp Usage").map { FakeNotion.text($0, "Activity") }), ["", "Code review", "news.com"])
    }

    func testWebsitesCanBeLeftOut() async throws {
        let personal = try await mac("a", "Personal", [day: ["web": 900]], visits: [
            Visit(app: "web", start: 1_798_000_000, end: 1_798_000_600, link: "gitlab.com/x"),
        ], websites: false)
        await personal.sync.sync()
        XCTAssertEqual(notion.rows("TrackApp Usage").count, 1)
        let work = try await mac("b", "Work")
        await work.sync.sync()
        XCTAssertEqual(work.others.day(day, of: id("a"))?.visits.map(\.link), [nil])
    }

    // MARK: Fewer requests, no duplicates

    func testOnlyChangedRowsAreSent() async throws {
        let mac = try await mac("a", "Personal", [day: ["code": 3600, "web": 600, "blip": 20]])
        await mac.sync.sync()
        XCTAssertEqual(notion.rows("TrackApp Usage").count, 2)
        let before = notion.writes()
        await mac.sync.sync()
        XCTAssertEqual(notion.writes(), before)
        try mac.write([day: ["code": 3665, "web": 600]])
        let next = try make("a")
        await next.sync.sync()
        XCTAssertEqual(notion.writes(), before + 2)
    }

    func testALostReplyMakesNoDuplicate() async throws {
        let mac = try await mac("a", "Personal", [day: ["code": 3600]])
        notion.failures = [("POST", "pages", .loseReply)]
        await mac.sync.sync()
        guard case .failed = mac.sync.status else { return XCTFail("\(mac.sync.status)") }
        await mac.sync.sync()
        guard case .done = mac.sync.status else { return XCTFail("\(mac.sync.status)") }
        XCTAssertEqual(notion.rows("TrackApp Days").count, 1)
        XCTAssertEqual(notion.rows("TrackApp Usage").count, 1)
    }

    func testAFreshInstallFindsItsRows() async throws {
        let first = try await mac("a", "Personal", [day: ["code": 3600, "web": 600]])
        await first.sync.sync()
        try FileManager.default.removeItem(at: folder.appendingPathComponent("a"))
        let again = try await mac("a", "Personal", [day: ["code": 3700, "web": 600]])
        await again.sync.sync()
        XCTAssertEqual(notion.rows("TrackApp Usage").count, 2)
        XCTAssertEqual(notion.rows("TrackApp Days").count, 1)
        XCTAssertEqual(again.others.names, [:])
    }

    func testARowDeletedInNotionComesBack() async throws {
        let mac = try await mac("a", "Personal", [day: ["code": 3600]])
        await mac.sync.sync()
        notion.pages[0].inTrash = true
        try mac.write([day: ["code": 7200]])
        let next = try make("a")
        await next.sync.sync()
        await next.sync.sync()
        XCTAssertEqual(notion.rows("TrackApp Days").count, 1)
    }

    func testAResetReachesNotionAndTheOtherMac() async throws {
        let work = try await mac("b", "Work")
        let mac = try await mac("a", "Personal", [day: ["code": 3600]])
        await mac.sync.sync()
        await work.sync.sync()
        try mac.write([day: [:]])
        let next = try make("a")
        await next.sync.sync()
        await work.sync.sync()
        XCTAssertEqual(notion.rows("TrackApp Usage").count, 0)
        XCTAssertEqual(work.others.day(day, of: id("a"))?.apps, [:])
    }

    // MARK: Failures

    func testOfflineKeepsTheOtherMacsNumbersAndRecovers() async throws {
        let personal = try await mac("a", "Personal", [day: ["code": 3600]])
        let work = try await mac("b", "Work", [day: ["code": 60]])
        await personal.sync.sync()
        await work.sync.sync()
        notion.failures = [("POST", "data_sources", .offline)]
        await work.sync.sync()
        guard case .failed = work.sync.status else { return XCTFail("\(work.sync.status)") }
        XCTAssertEqual(work.others.day(day, of: id("a"))?.apps["code"]?.seconds, 3600)
        await work.sync.sync()
        guard case .done = work.sync.status else { return XCTFail("\(work.sync.status)") }
    }

    func testWaitsAsLongAsNotionSays() async throws {
        let mac = try await mac("a", "Personal", [day: ["code": 3600]])
        notion.failures = [("POST", "pages", .busy)]
        await mac.sync.sync()
        guard case .done = mac.sync.status else { return XCTFail("\(mac.sync.status)") }
        XCTAssertTrue(notion.waits.contains(7))
        XCTAssertEqual(notion.rows("TrackApp Days").count, 1)
    }

    func testRowsFromStrangersAreIgnored() async throws {
        let work = try await mac("b", "Work")
        let table = "ds-" + notion.databases.first { $0.title == "TrackApp Days" }!.id
        for (key, data) in [("../../evil|\(id("a"))", "x"), ("\(day)|../../../evil", "x"), ("\(day)|\(id("a"))", "damaged")] {
            let properties: [String: Any] = [
                "Key": ["title": [["text": ["content": key]]]], "Data": ["rich_text": [["text": ["content": data]]]],
            ]
            notion.pages.append(.init(id: key, table: table, properties: properties, edited: notion.now))
        }
        await work.sync.sync()
        XCTAssertEqual(work.others.names, [:])
        guard case .done = work.sync.status else { return XCTFail("\(work.sync.status)") }
    }

    func testDisconnectForgetsTheTokenButKeepsNotion() async throws {
        let personal = try await mac("a", "Personal", [day: ["code": 3600]])
        let work = try await mac("b", "Work", [day: ["code": 60]])
        await personal.sync.sync()
        await work.sync.sync()
        await work.sync.disconnect()
        XCTAssertNil(work.token())
        XCTAssertNil(work.sync.config)
        XCTAssertEqual(work.others.names, [:])
        XCTAssertEqual(work.store.days[day]?.count, 1)
        XCTAssertEqual(notion.rows("TrackApp Days").count, 2)
    }

    // MARK: Phones

    func testAPhoneAppearsOnTheOtherMacUnderItsName() async throws {
        let personal = try await mac("a", "Personal", [day: ["code": 3600]]), work = try await mac("b", "Work")
        collect(personal, day, [visit("yt", 0, 600)])
        await personal.sync.sync()
        await work.sync.sync()
        XCTAssertEqual(work.others.names, [id("a"): "Personal", phone: "Phone"])
        XCTAssertEqual(work.others.day(day, of: phone)?.apps["yt"]?.seconds, 600)
        XCTAssertEqual(notion.rows("TrackApp Usage").count, 2)
        XCTAssertEqual(Set(notion.rows("TrackApp Usage").map { deviceColumn($0) }), ["Personal", "Phone"])
    }

    func testLateDataUpdatesYesterdaysRow() async throws {
        let mac = try await mac("a", "Personal", [day: ["code": 3600], "2026-12-24": ["code": 60]])
        collect(mac, day, [visit("yt", 0, 600)])
        collect(mac, "2026-12-24", [visit("yt", 86_400, 86_460)])
        await mac.sync.sync()
        await mac.sync.sync()
        collect(mac, day, [visit("yt", 600, 900)])
        await mac.sync.sync()
        let row = notion.rows("TrackApp Days").first { FakeNotion.text($0, "Key") == "\(day)|\(phone)" }
        XCTAssertEqual(row.flatMap { DeviceDay(packed: FakeNotion.text($0, "Data")) }?.seconds, 900)
    }

    func testWeeksAddedAtOnceAreAllSent() async throws {
        let mac = try await mac("a", "Personal", [day: ["code": 3600]])
        await mac.sync.sync()
        for number in 1...20 { collect(mac, String(format: "2026-11-%02d", number), [visit("yt", number * 100, number * 100 + 70)]) }
        await mac.sync.sync()
        XCTAssertEqual(notion.rows("TrackApp Days").count, 21)
    }

    func testCleaningUpOneDeviceLeavesTheOther() async throws {
        let first = try await mac("a", "Personal", [day: ["code": 3600]])
        collect(first, day, [visit("yt", 0, 600)])
        await first.sync.sync()
        XCTAssertEqual(notion.rows("TrackApp Usage").count, 2)
        // Only this Mac's time is reset.
        try first.write([day: [:]])
        let next = try make("a")
        await next.sync.sync()
        XCTAssertEqual(notion.rows("TrackApp Usage").map { FakeNotion.text($0, "App") }, ["yt"])
        XCTAssertEqual(notion.rows("TrackApp Days").count, 2)
    }

    func testTwoMacsWithTheSamePhoneAgreeAndStopWriting() async throws {
        let personal = try await mac("a", "Personal"), work = try await mac("b", "Work")
        collect(personal, day, [visit("yt", 0, 600), visit("old", 700, 800)])
        collect(work, day, [visit("yt", 60, 600), visit("new", 900, 990)])
        for _ in 0..<3 {
            await personal.sync.sync()
            await work.sync.sync()
        }
        let expected = [visit("yt", 0, 600), visit("old", 700, 800), visit("new", 900, 990)]
        XCTAssertEqual(personal.others.day(day, of: phone)?.visits, expected)
        XCTAssertEqual(work.others.day(day, of: phone)?.visits, expected)
        let writes = notion.writes()
        await personal.sync.sync()
        await work.sync.sync()
        XCTAssertEqual(notion.writes(), writes)
        XCTAssertEqual(notion.rows("TrackApp Days").count, 1)
    }

    func testAFreshInstallGetsOldPhoneDaysBack() async throws {
        let first = try await mac("a", "Personal"), old = "2026-10-01"
        collect(first, old, [visit("yt", 0, 600)], apps: ["yt": ("YouTube", .browsing)])
        await first.sync.sync()
        for collectsFirst in [true, false] {
            let name = collectsFirst ? "b" : "c", again = try await mac(name, "New")
            if collectsFirst { collect(again, day, [visit("x", 0, 60)]) }
            await again.sync.sync()
            if !collectsFirst { collect(again, day, [visit("x", 0, 60)]) }
            await again.sync.sync()
            XCTAssertEqual(again.others.day(old, of: phone)?.apps["yt"],
                           .init(name: "YouTube", seconds: 600, hours: visit("yt", 0, 600).hours, category: .browsing))
        }
        XCTAssertEqual(notion.rows("TrackApp Days").count, 2)
    }

    func testDisconnectKeepsThePhone() async throws {
        let personal = try await mac("a", "Personal", [day: ["code": 3600]]), work = try await mac("b", "Work")
        collect(work, day, [visit("yt", 0, 600)])
        await personal.sync.sync()
        await work.sync.sync()
        XCTAssertEqual(work.others.names.count, 2)
        await work.sync.disconnect()
        XCTAssertEqual(work.others.names, [phone: "Phone"])
        XCTAssertNil(work.others.day(day, of: id("a")))
        let relaunched = try make("b")
        XCTAssertEqual(relaunched.others.names, [phone: "Phone"])
        XCTAssertEqual(relaunched.others.day(day, of: phone)?.seconds, 600)
    }

    // MARK: Totals

    func testOverlapCountsOncePerExtraDevice() {
        let start = Int(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9, minute: 50))!.timeIntervalSince1970)
        func visit(_ from: Int, _ to: Int) -> Visit { Visit(app: "a", start: start + from * 60, end: start + to * 60) }
        XCTAssertEqual(DeviceUsage.overlap([visit(0, 30), visit(5, 15)]), [9: 300, 10: 300])
        XCTAssertEqual(DeviceUsage.overlap([visit(0, 5), visit(0, 5), visit(0, 5)]), [9: 600])
        XCTAssertEqual(DeviceUsage.overlap([visit(0, 10), visit(10, 20)]), [:])
    }

    func testReportTotalCountsOverlapOnce() {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23))!
        let days = [day: ["code": UsageRecord(appName: "Code", seconds: 3600, hours: [9: 1800, 10: 1800])]]
        var filter = ReportFilter(days: date...date)
        func report() -> Report { Report(days: days, filter: filter, category: { _ in .coding }, overlap: { _ in [9: 600, 10: 60] }) }
        XCTAssertEqual(report().total, 2940)
        XCTAssertEqual(report().apps.map(\.seconds), [3600])
        filter.hours = 9..<10
        XCTAssertEqual(report().total, 1200)
    }

    func testTimerAddsTheOtherDevices() {
        let tracker = UsageTracker(), start = Date()
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        tracker.tick(currentApp: app, now: start)
        tracker.tick(currentApp: app, now: start + 60)
        let here = tracker.currentUsage!.seconds
        tracker.elsewhere = ["Work": ["com.apple.finder": 100, "x": 5], "Home": ["com.apple.finder": 10]]
        XCTAssertEqual(tracker.currentUsage!.seconds, here + 110)
        XCTAssertEqual(tracker.usages["com.apple.finder"]!.seconds, here)
    }

    func testSummaryAddsTheOtherDevices() {
        let here = ["a": UsageTracker.AppUsage(id: "a", name: "A", icon: nil, seconds: 100, hours: [9: 100])]
        let other = DeviceDay(device: "Work", apps: [
            "a": .init(name: "A", seconds: 50, hours: [9: 20, 10: 30], category: .coding),
            "b": .init(name: "B", seconds: 5, hours: [:], category: .other),
        ], visits: [])
        let merged = TodaySummary.merge(here, [other]).sorted { $0.id < $1.id }
        XCTAssertEqual(merged.map(\.seconds), [150, 5])
        XCTAssertEqual(merged[0].hours, [9: 120, 10: 30])
    }

    func testABusyDayFitsInOneRow() throws {
        let start = 1_798_000_000
        let visits = (0..<4000).map {
            Visit(app: "com.example.app\($0 * 7919 % 23)", start: start + $0 * 20, end: start + $0 * 20 + 1 + $0 * 31 % 19,
                  link: $0 % 3 == 0 ? "#browsing#site\($0 % 41).com" : nil)
        }
        let day = DeviceDay(device: "Work", apps: [:], visits: visits)
        XCTAssertLessThan(day.packed.count, 25 * 2000)
        XCTAssertEqual(DeviceDay(packed: day.packed), day)
    }

    // MARK: Helpers

    private struct Mac {
        let folder: URL
        let store: DataStore, others: OtherDevices, activities: ActivityStore, sync: NotionSync
        let token: () -> String?

        func write(_ days: [String: [String: Int]]) throws {
            let json = ["days": days.mapValues { $0.mapValues { ["appName": "App", "seconds": $0] as [String: Any] } }]
            try JSONSerialization.data(withJSONObject: json).write(to: folder.appendingPathComponent("usage.json"))
        }
    }

    private let phone = "0123456789ab"

    /// What `PhoneUsage` does with the visits it read.
    private func collect(_ mac: Mac, _ day: String, _ visits: [Visit], apps: [String: OtherDevices.AppInfo] = [:]) {
        mac.others.collected.insert(phone)
        mac.others.add(visits, day, of: phone, name: "Phone", apps: apps)
    }

    private func visit(_ app: String, _ start: Int, _ end: Int) -> Visit {
        Visit(app: app, start: 1_798_000_000 + start, end: 1_798_000_000 + end)
    }

    private func deviceColumn(_ row: FakeNotion.Page) -> String? {
        ((row.properties["Device"] as? [String: Any])?["select"] as? [String: Any])?["name"] as? String
    }

    private func id(_ name: String) -> String { String(repeating: name, count: 12) }
    private var tokens: [String: String] = [:]

    /// Reads what an earlier Mac with the same name left on disk, like a relaunch.
    private func make(_ name: String) throws -> Mac {
        let folder = folder.appendingPathComponent(name), suite = "\(self.folder.lastPathComponent)-\(name)"
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let defaults = UserDefaults(suiteName: suite)!
        let store = DataStore(fileURL: folder.appendingPathComponent("usage.json"))
        let others = OtherDevices(folder: folder.appendingPathComponent("devices"), defaults: defaults), activities = ActivityStore(defaults: defaults)
        let categories = CategoryStore(defaults: defaults)
        categories.elsewhere = { others.categories[$0] }
        let sync = NotionSync(
            store: store, others: others, categories: categories, activities: activities, deviceID: id(name),
            tokens: TokenStore { self.tokens[name] } save: { self.tokens[name] = $0 } delete: { self.tokens[name] = nil },
            defaults: defaults, stateURL: folder.appendingPathComponent("sync-state.json"), makeClient: notion.client)
        return Mac(folder: folder, store: store, others: others, activities: activities, sync: sync) { self.tokens[name] }
    }

    private func mac(
        _ name: String, _ device: String, _ days: [String: [String: Int]] = [:], visits: [Visit] = [], websites: Bool = true
    ) async throws -> Mac {
        try make(name).write(days)
        if !visits.isEmpty {
            try JSONEncoder().encode(visits).write(to: folder.appendingPathComponent("\(name)/visits/\(day).json"))
        }
        let mac = try make(name)
        try await mac.sync.connect(token: "good", page: page, device: device, includesWebsites: websites)
        return mac
    }
}
