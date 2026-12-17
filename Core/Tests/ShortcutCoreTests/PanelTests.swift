import XCTest
@testable import ShortcutCore

final class PanelTests: XCTestCase {
    func testLinesSkipRemovedAndMissingPicks() {
        let a = Shortcut(name: "Quick capture", keys: "⌃ ⌥ Space")
        let b = Shortcut(name: "Gone", keys: "⌘ G", removedAt: Date())
        let c = Shortcut(name: "Capture area", keys: "⌃ ⌥ Q")
        let groups = [AppGroup(name: "Example A", colour: "purple", shortcuts: [a, b]),
                      AppGroup(name: "Example B", colour: "green", shortcuts: [c])]
        let h = PanelHeading(name: "Capture", colour: "amber", picks: [c.id, b.id, UUID(), a.id])
        let lines = PanelRules.lines(h, groups: groups)
        XCTAssertEqual(lines.map(\.shortcut.name), ["Capture area", "Quick capture"])
        XCTAssertEqual(lines.first?.appName, "Example B")
    }

    func testPickOnceAndColours() {
        var p = TopPanel(headings: [PanelHeading(name: "Send", colour: "amber")])
        let id = UUID()
        PanelRules.pick(id, heading: p.headings[0].id, in: &p)
        PanelRules.pick(id, heading: p.headings[0].id, in: &p)
        XCTAssertEqual(p.headings[0].picks, [id])
        XCTAssertFalse(PanelRules.colours.contains("teal"))
        XCTAssertEqual(PanelRules.nextColour(used: ["amber"]), "purple")
        XCTAssertEqual(PanelRules.colour(after: "green"), "amber")
    }

    func testFrameCentredAtTopAndKeptOnScreen() {
        let area = PanelBox(x: 0, y: 25, width: 1312, height: 800)
        let first = PanelRules.frame(TopPanel(), columns: 4, height: 120, area: area)
        XCTAssertEqual(first.width, 976)
        XCTAssertEqual(first.x, 168)
        XCTAssertEqual(first.y, 31)
        let off = PanelRules.frame(TopPanel(left: 5000, top: -40, width: 400), columns: 4, height: 120, area: area)
        XCTAssertEqual(off.x, 912)
        XCTAssertEqual(off.y, 25)
    }

    func testOldListReadsWithEmptyPanel() throws {
        let old = #"{"version":1,"groups":[{"name":"Example","colour":"blue","shortcuts":[]}]}"#
        let lib = try ShortcutLibrary.decode(Data(old.utf8))
        XCTAssertTrue(lib.panel.headings.isEmpty)
        let again = try ShortcutLibrary.decode(try lib.encoded())
        XCTAssertEqual(again.panel, lib.panel)
    }

    func testSearchFindsByNameCardKeysAndHyper() {
        let play = Shortcut(name: "Play or pause", keys: "⌃ ⌥ ⇧ ⌘ P")
        let copy = Shortcut(name: "Copy the path", keys: "⌘ ⌥ C")
        let gone = Shortcut(name: "Play old", keys: "⌘ P", removedAt: Date())
        let groups = [AppGroup(name: "Spötify", colour: "green", shortcuts: [play, gone]),
                      AppGroup(name: "Finder", colour: "blue", shortcuts: [copy])]
        XCTAssertEqual(PanelRules.search("", groups: groups).map(\.shortcut.id), [play.id, copy.id])
        XCTAssertEqual(PanelRules.search("spotify", groups: groups).map(\.shortcut.id), [play.id])
        XCTAssertEqual(PanelRules.search("hyper p", groups: groups).map(\.shortcut.id), [play.id])
        XCTAssertEqual(PanelRules.search("PATH finder", groups: groups).map(\.shortcut.id), [copy.id])
        XCTAssertTrue(PanelRules.search("play old", groups: groups).isEmpty)
        XCTAssertTrue(PanelRules.search("hyper", groups: [groups[1]]).isEmpty)
        XCTAssertTrue(PanelRules.search("hyper c", groups: groups).isEmpty)   // "c" in "Spötify" is not the key C
        XCTAssertEqual(PanelRules.search("  hyper\tP ", groups: groups).map(\.shortcut.id), [play.id])
    }

    func testHyperShowsAsOneKeyAndCanBeTyped() {
        XCTAssertEqual(Rules.displayParts("⌃ ⌥ ⇧ ⌘ P"), ["Hyper", "P"])
        XCTAssertEqual(Rules.displayParts("⌘ ⇧ ⌃ ⌥ Space"), ["Hyper", "Space"])
        XCTAssertEqual(Rules.displayParts("⌃ ⌥ Q"), ["⌃", "⌥", "Q"])
        XCTAssertEqual(Rules.cleanKeys("hyper p"), "⌃ ⌥ ⇧ ⌘ P")
        XCTAssertEqual(Rules.cleanKeys("Hyper Space"), "⌃ ⌥ ⇧ ⌘ Space")
        XCTAssertEqual(Rules.cleanKeys("⌘ Hyper P"), "⌘ ⌃ ⌥ ⇧ P")
    }
}
