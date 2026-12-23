import AppKit
import XCTest
@testable import TrackApp

@MainActor
final class WebsiteTests: XCTestCase {
    private let chrome = "com.google.Chrome"

    // MARK: Links

    func testLinkKeepsOnlyHostAndPath() {
        XCTAssertEqual(BrowserTab.link(from: "https://www.GitLab.com/team/app/-/merge_requests/12?tab=notes#note_1"),
                       "gitlab.com/team/app/-/merge_requests/12")
        XCTAssertEqual(BrowserTab.link(from: "https://user:secret@example.com:8443/a/"), "example.com/a")
        XCTAssertEqual(BrowserTab.link(from: "http://localhost:3000/login?token=1"), "localhost/login")
        XCTAssertEqual(BrowserTab.link(from: "https://example.com"), "example.com")
    }

    func testOtherAddressesHaveNoLink() {
        for url in ["chrome://newtab", "about:blank", "file:///Users/me/a.pdf", "javascript:alert(1)", "", "nonsense"] {
            XCTAssertNil(BrowserTab.link(from: url), url)
        }
    }

    func testPrivateWindowsAreAskedForWhereTheBrowserSaysSo() {
        XCTAssertTrue(BrowserTab.script(for: chrome)!.contains("incognito"))
        XCTAssertFalse(BrowserTab.script(for: "company.thebrowser.dia")!.contains("incognito"))
        XCTAssertTrue(BrowserTab.script(for: "com.apple.Safari")!.contains("URL of front document"))
        XCTAssertNil(BrowserTab.script(for: "org.mozilla.firefox"))
    }

    // MARK: Asking

    func testAsksAtOnceThenEveryFiveSecondsAndNeverTwiceAtATime() {
        var state = BrowserTab.Polling()
        XCTAssertTrue(state.tick(browser: chrome, now: 0).ask)
        XCTAssertFalse(state.tick(browser: chrome, now: 10).ask)
        state.finish(.link("a.com"), browser: chrome, now: 10)
        XCTAssertTrue(state.tick(browser: chrome, now: 11).ask)
        state.finish(.link("a.com"), browser: chrome, now: 11.1)
        XCTAssertFalse(state.tick(browser: chrome, now: 12).ask)
        XCTAssertEqual(state.tick(browser: chrome, now: 13).link, "a.com")
        XCTAssertTrue(state.tick(browser: chrome, now: 16).ask)
    }

    func testAHangingBrowserLosesItsLink() {
        var state = BrowserTab.Polling()
        _ = state.tick(browser: chrome, now: 0)
        state.finish(.link("a.com"), browser: chrome, now: 0.1)
        XCTAssertTrue(state.tick(browser: chrome, now: 5).ask)
        XCTAssertEqual(state.tick(browser: chrome, now: 9).link, "a.com")
        XCTAssertNil(state.tick(browser: chrome, now: 11).link)
    }

    func testEachBrowserIsAskedAtOnceWhenItComesToTheFront() {
        var state = BrowserTab.Polling()
        _ = state.tick(browser: chrome, now: 0)
        state.finish(.link("a.com"), browser: chrome, now: 0.1)
        XCTAssertNil(state.tick(browser: nil, now: 1).link)
        XCTAssertTrue(state.tick(browser: "com.apple.Safari", now: 2).ask)
        XCTAssertNil(state.tick(browser: "com.apple.Safari", now: 2).link)
        state.finish(.none, browser: "com.apple.Safari", now: 2.1)
        XCTAssertTrue(state.tick(browser: chrome, now: 3).ask)
    }

    func testRefusedPermissionIsRememberedUntilItWorks() {
        var state = BrowserTab.Polling()
        _ = state.tick(browser: chrome, now: 0)
        state.finish(.refused, browser: chrome, now: 0.1)
        XCTAssertEqual(state.refused, [chrome])
        XCTAssertNil(state.tick(browser: chrome, now: 1).link)
        _ = state.tick(browser: chrome, now: 6)
        state.finish(.link("a.com"), browser: chrome, now: 6.1)
        XCTAssertEqual(state.refused, [])
    }

    // MARK: Activities

    func testKnownActivities() {
        let store = ActivityStore(defaults: defaults())
        XCTAssertEqual(store.activity(for: "git.example.org/team/app/-/merge_requests/12"), Activity(name: "Code review", category: .coding))
        XCTAssertEqual(store.activity(for: "github.com/me/app/pull/3"), Activity(name: "Code review", category: .coding))
        XCTAssertEqual(store.activity(for: "github.com/me/app"), Activity(name: "github.com", category: .browsing))
        XCTAssertEqual(store.activity(for: "mail.google.com/mail/u/0"), Activity(name: "Mail", category: .communication))
        XCTAssertEqual(store.activity(for: "localhost/login"), Activity(name: "Local development", category: .coding))
    }

    func testOwnRulesWinAndTheMoreExactOneFirst() {
        let own = defaults(), store = ActivityStore(defaults: own)
        store.add(ActivityStore.Rule(host: "gitlab.com", text: "", name: "GitLab", category: .coding))
        store.add(ActivityStore.Rule(host: "gitlab.com", text: "/issues", name: "Planning", category: .other))
        let next = ActivityStore(defaults: own)
        XCTAssertEqual(next.activity(for: "gitlab.com/a/-/issues/1").name, "Planning")
        XCTAssertEqual(next.activity(for: "gitlab.com/a/-/merge_requests/1").name, "GitLab")
        XCTAssertEqual(next.activity(for: "docs.gitlab.com/a").name, "GitLab")
        XCTAssertEqual(next.activity(for: "notgitlab.com").name, "notgitlab.com")
        next.remove(next.rules[0])
        XCTAssertEqual(ActivityStore(defaults: own).rules.count, 1)
    }

    func testANewRuleForTheSameLinksReplacesTheOld() {
        let store = ActivityStore(defaults: defaults())
        store.add(ActivityStore.Rule(host: "a.com", text: "", name: "One", category: .other))
        store.add(ActivityStore.Rule(host: "a.com", text: "", name: "Two", category: .coding))
        XCTAssertEqual(store.rules.map(\.name), ["Two"])
    }

    // MARK: Visits and totals

    func testANewLinkStartsANewVisit() {
        let tracker = UsageTracker(), start = Date(timeIntervalSince1970: 1_000_000)
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        tracker.tick(currentApp: app, link: "a.com", now: start)
        tracker.tick(currentApp: app, link: "a.com", now: start + 10)
        tracker.tick(currentApp: app, link: "b.com", now: start + 20)
        tracker.tick(currentApp: nil, now: start + 25)
        XCTAssertEqual(tracker.visits.map(\.link), ["a.com", "b.com"])
        XCTAssertEqual(tracker.visits.map(\.seconds), [20, 5])
    }

    func testTheMomentBeforeTheBrowserAnswersBelongsToTheFirstLink() {
        let tracker = UsageTracker(), start = Date(timeIntervalSince1970: 1_000_000)
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        tracker.tick(currentApp: app, now: start)
        tracker.tick(currentApp: app, link: "a.com", now: start + 1)
        tracker.tick(currentApp: app, link: nil, now: start + 30)
        tracker.tick(currentApp: app, link: "b.com", now: start + 60)
        tracker.tick(currentApp: nil, now: start + 70)
        XCTAssertEqual(tracker.visits.map(\.link), ["a.com", nil, "b.com"])
        XCTAssertEqual(tracker.visits.map(\.seconds), [30, 30, 10])
    }

    func testTimelineJoinsPagesOfTheSameActivity() {
        let timeline = DayTimeline(visits: [
            Visit(app: "web", start: 0, end: 100, link: "a.com/1"), Visit(app: "web", start: 100, end: 200, link: "a.com/2"),
            Visit(app: "web", start: 200, end: 300, link: "b.com"), Visit(app: "web", start: 300, end: 400),
        ], names: [:], category: { _ in .browsing }) { Activity(name: ActivityStore.host(of: $0), category: .coding) }
        XCTAssertEqual(timeline.visits.map(\.seconds), [200, 100, 100])
        XCTAssertEqual(timeline.visits.map { timeline.activity(of: $0)?.name }, ["a.com", "b.com", nil])
    }

    func testGoalCountsWebsitesByActivity() {
        let usage = UsageTracker.AppUsage(id: "web", name: "Web", icon: nil, seconds: 1000)
        let seconds = TodaySummary.seconds(
            in: .coding, [usage], visits: [Visit(app: "web", start: 0, end: 600, link: "review"), Visit(app: "web", start: 600, end: 1000)],
            of: { _ in .browsing }, activity: { Activity(name: $0, category: .coding) })
        XCTAssertEqual(seconds, 600)
    }

    func testHourFilterAppliesToWebsites() {
        let report = WebsiteReport(links: [["web": ["a.com": [9: 50, 10: 70], "b.com": [8: 5]]]], hours: 9..<10) {
            Activity(name: $0, category: .other)
        }
        XCTAssertEqual(report.items.map(\.seconds), [50])
    }

    func testVisitsWithoutLinksStillLoad() throws {
        let visits = try JSONDecoder().decode([Visit].self, from: Data(#"[{"app":"a","start":1,"end":5}]"#.utf8))
        XCTAssertEqual(visits, [Visit(app: "a", start: 1, end: 5)])
    }

    func testVisitIsSplitAtTheHour() {
        let start = Int(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9, minute: 59))!.timeIntervalSince1970)
        XCTAssertEqual(Visit(app: "a", start: start, end: start + 120).hours, [9: 60, 10: 60])
    }

    func testBrowserTimeGoesToTheCategoryOfItsActivity() {
        let split = Activity.split(1000, own: .browsing, links: ["review": 600, "news": 100]) {
            Activity(name: $0, category: $0 == "review" ? .coding : .browsing)
        }
        XCTAssertEqual(split, [.coding: 600, .browsing: 400])
    }

    func testReportUsesActivitiesForCategoriesButKeepsAppTotals() {
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23))!
        let report = Report(
            days: ["2026-12-23": ["web": UsageRecord(appName: "Web", seconds: 1000, hours: [9: 1000])]],
            filter: ReportFilter(days: day...day), category: { _ in .browsing },
            links: { _ in ["web": ["review": [9: 600]]] }, activity: { Activity(name: $0, category: .coding) }
        )
        XCTAssertEqual(report.total, 1000)
        XCTAssertEqual(report.apps.map(\.seconds), [1000])
        XCTAssertEqual(report.bars[9].seconds, [.coding: 600, .browsing: 400])
    }

    func testWebsiteReportGroupsLinksByActivity() {
        let report = WebsiteReport(links: [["web": ["a.com/1": [9: 50], "a.com/2": [9: 100]], "other": ["a.com/1": [10: 70], "b.com": [1: 10]]]]) {
            Activity(name: $0.hasPrefix("a") ? "A" : "B", category: .other)
        }
        XCTAssertEqual(report.items.map(\.activity.name), ["A", "B"])
        XCTAssertEqual(report.items[0].seconds, 220)
        XCTAssertEqual(report.items[0].links.map(\.link), ["a.com/1", "a.com/2"])
        XCTAssertEqual(report.items[0].links.map(\.seconds), [120, 100])
    }

    private func defaults() -> UserDefaults {
        let suite = UUID().uuidString
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return UserDefaults(suiteName: suite)!
    }
}
