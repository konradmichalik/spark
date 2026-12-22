import XCTest
@testable import Spark

final class PopoverFrameTests: XCTestCase {
    private let window = NSRect(x: 2195, y: 500, width: 320, height: 613)

    func testShrinksToTheContentAndStaysUnderTheMenuBar() {
        let frame = PopoverFrame.fitted(window, contentHeight: 389, top: 1117)

        XCTAssertEqual(frame, NSRect(x: 2195, y: 728, width: 320, height: 389))
    }

    func testGrowsDownwards() {
        let frame = PopoverFrame.fitted(window, contentHeight: 700, top: 1117)

        XCTAssertEqual(frame, NSRect(x: 2195, y: 417, width: 320, height: 700))
    }

    func testRoundsAFractionalContentHeightUp() {
        let frame = PopoverFrame.fitted(window, contentHeight: 388.5, top: 1117)

        XCTAssertEqual(frame.height, 389)
    }

    func testKeepsTheHeightBeforeTheContentIsLaidOut() {
        let frame = PopoverFrame.fitted(window, contentHeight: 0, top: 1117)

        XCTAssertEqual(frame, NSRect(x: 2195, y: 504, width: 320, height: 613))
    }
}
