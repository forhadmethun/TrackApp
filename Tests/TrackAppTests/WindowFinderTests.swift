import XCTest
@testable import TrackApp

final class WindowFinderTests: XCTestCase {
    private let main = CGRect(x: 0, y: 30, width: 1000, height: 700)

    func testDropdownInsideAWindowIsSkipped() {
        XCTAssertEqual(WindowFinder.mainFrame(frontToBack: [CGRect(x: 100, y: 80, width: 600, height: 300), main]), main)
    }

    func testSmallerWindowPartlyOutsideIsUsed() {
        let front = CGRect(x: 700, y: 400, width: 500, height: 400)
        XCTAssertEqual(WindowFinder.mainFrame(frontToBack: [front, main]), front)
    }

    func testLargeWindowOverALargerOneIsUsed() {
        let front = CGRect(x: 50, y: 60, width: 800, height: 600)
        XCTAssertEqual(WindowFinder.mainFrame(frontToBack: [front, main]), front)
    }

    func testNoWindows() { XCTAssertNil(WindowFinder.mainFrame(frontToBack: [])) }
}
