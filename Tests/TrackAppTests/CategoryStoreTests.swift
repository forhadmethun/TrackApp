import XCTest
@testable import TrackApp

@MainActor
final class CategoryStoreTests: XCTestCase {
    func testGuesses() {
        XCTAssertEqual(AppCategory.guess(bundleID: "com.google.Chrome", declared: nil), .browsing)
        XCTAssertEqual(AppCategory.guess(bundleID: "com.apple.Safari", declared: "public.app-category.productivity"), .browsing)
        XCTAssertEqual(AppCategory.guess(bundleID: "x", declared: "public.app-category.developer-tools"), .coding)
        XCTAssertEqual(AppCategory.guess(bundleID: "x", declared: "public.app-category.social-networking"), .communication)
        XCTAssertEqual(AppCategory.guess(bundleID: "x", declared: "public.app-category.music"), .other)
        XCTAssertEqual(AppCategory.guess(bundleID: "x", declared: nil), .other)
    }

    func testChangeSurvivesRelaunchAndPickingTheGuessForgetsIt() {
        let name = UUID().uuidString, defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        CategoryStore(defaults: defaults).set(.coding, for: "com.google.Chrome")
        let next = CategoryStore(defaults: defaults)
        XCTAssertEqual(next.category(for: "com.google.Chrome"), .coding)
        next.set(.browsing, for: "com.google.Chrome")
        XCTAssertEqual(defaults.dictionary(forKey: "categories")?.count, 0)
    }
}
