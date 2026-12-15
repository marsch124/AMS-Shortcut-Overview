import CoreGraphics
import XCTest
@testable import ShortcutCore

/// 0.9.7: the picture guide. All sizes and numbers are invented.
final class GuideTests: XCTestCase {
    func testGuideZoomIsOneAndAHalfWithRoomAndShrinksToFitButNotUnderHalf() {
        XCTAssertEqual(GuideZoom.forScreen(natural: CGSize(width: 290, height: 156), lines: 7, screen: CGSize(width: 1728, height: 1080)), 1.5)
        XCTAssertEqual(GuideZoom.forScreen(natural: CGSize(width: 700, height: 520), lines: 7, screen: CGSize(width: 1312, height: 815)),
                       (815 - 150 - 7 * 24) / 520, accuracy: 0.001)
        XCTAssertEqual(GuideZoom.forScreen(natural: CGSize(width: 700, height: 520), lines: 7, screen: CGSize(width: 300, height: 300)), 0.5)
    }

    func testEveryNumberedLineNeedsItsCircleAndBackAgain() {
        XCTAssertTrue(GuideCheck.problems(lineNumbers: [1, 2, 3], circleNumbers: [3, 1, 2]).isEmpty)
        XCTAssertEqual(GuideCheck.problems(lineNumbers: [1, 2, 3], circleNumbers: [1, 2]), ["line 3 has no circle"])
        XCTAssertEqual(GuideCheck.problems(lineNumbers: [1], circleNumbers: [1, 4]), ["circle 4 has no line"])
        XCTAssertEqual(GuideCheck.problems(lineNumbers: [1, 1], circleNumbers: [1]), ["a line number is used twice"])
    }
}
