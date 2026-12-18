import XCTest
@testable import ShortcutCore

final class AppMatchTests: XCTestCase {
    func testCardNamesFindTheirApps() {
        let apps = ["AMS Hand Over", "AMS Launch Mate", "Autodesk Fusion", "Autodesk Fusion Service Utility",
                    "Finder", "Spotify", "AMS Dictation Companion", "AMS Calendar Menu"]
        XCTAssertEqual(AppMatch.match(card: "Hand Over capture", appNames: apps), "AMS Hand Over")
        XCTAssertEqual(AppMatch.match(card: "Fusion", appNames: apps), "Autodesk Fusion")
        XCTAssertEqual(AppMatch.match(card: "finder", appNames: apps), "Finder")
        XCTAssertEqual(AppMatch.match(card: "Calendar Menu", appNames: apps), "AMS Calendar Menu")
        XCTAssertNil(AppMatch.match(card: "Dictation", appNames: apps))
        XCTAssertNil(AppMatch.match(card: "System", appNames: ["System Settings"]))
        XCTAssertEqual(AppMatch.match(card: "Mail", appNames: ["Mail", "AMS Mail"]), "AMS Mail")
        XCTAssertEqual(AppMatch.match(card: "Mail", appNames: ["AMS Mail", "Mail"]), "AMS Mail")
        XCTAssertNil(AppMatch.match(card: "My apps' keys", appNames: apps))
        XCTAssertNil(AppMatch.match(card: "Hand", appNames: apps.filter { $0 != "AMS Hand Over" }))
    }
}
