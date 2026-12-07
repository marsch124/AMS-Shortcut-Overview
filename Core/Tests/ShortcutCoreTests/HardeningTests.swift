import XCTest
@testable import ShortcutCore

final class HardeningTests: XCTestCase {
    var folder: URL!
    var store: LibraryStore!
    var cal = Calendar(identifier: .gregorian)
    let fm = FileManager.default

    override func setUp() {
        cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        folder = fm.temporaryDirectory.appendingPathComponent("shortcut-hard-\(UUID().uuidString)", isDirectory: true)
        store = LibraryStore(folder: folder)
    }
    override func tearDown() { try? fm.removeItem(at: folder) }

    func lib(_ names: String...) -> ShortcutLibrary {
        ShortcutLibrary(groups: names.map { AppGroup(name: $0, colour: "blue", shortcuts: [Shortcut(name: "s", keys: "A")]) })
    }
    func day(_ d: Int, hour: Int = 9) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: d, hour: hour))! }
    func dec(_ json: String) throws -> ShortcutLibrary { try ShortcutLibrary.decode(Data(json.utf8)) }

    // MARK: Strict decoding

    func testPresentButDamagedFieldsThrow() {
        let bad = [
            #"{"version":1,"groups":[{"name":"Notes","colour":"blue","shortcuts":[{"name":"x","keys":5}]}]}"#,
            #"{"version":1,"groups":[{"name":"Notes","colour":"blue","shortcuts":[{"name":"x","addedAt":"yesterday"}]}]}"#,
            #"{"version":1,"groups":"oops"}"#,
            #"{"version":1,"groups":[{"name":"Notes","shortcuts":[]}],"panel":{"headings":[{"name":"A","picks":["nope"]}]}}"#,
            #"{"version":"one","groups":[]}"#,
        ]
        for json in bad { XCTAssertThrowsError(try dec(json), json) }
    }

    func testDamagedFieldFileIsSetAsideAndSafetyCopyUsed() throws {
        try store.save(lib("Notes"), now: day(16), calendar: cal)
        try store.save(lib("Notes", "Mail"), now: day(16, hour: 10), calendar: cal)
        try Data(#"{"version":1,"groups":[{"name":"Mail","colour":"blue","shortcuts":[{"name":"x","keys":5}]}]}"#.utf8).write(to: store.file)
        let loaded = store.load(now: day(18))
        XCTAssertEqual(loaded.source, .safetyCopy)
        XCTAssertEqual(loaded.library?.groups.map(\.name), ["Notes"])
        XCTAssertNotNil(loaded.setAside)
        XCTAssertFalse(fm.fileExists(atPath: store.file.path))
    }

    func testMissingAndNullFieldsGetDefaultsAndFractionalDatesRead() throws {
        let l = try dec(#"{"groups":[{"name":"Notes","removedAt":null,"shortcuts":[{"name":"x","keys":"⌘ N","addedAt":"2026-11-16T08:00:00.123Z","learnedAt":"2026-11-17T08:00:00Z"}]}]}"#)
        XCTAssertEqual(l.version, 1)
        XCTAssertEqual(l.groups[0].colour, "purple")
        XCTAssertNil(l.groups[0].removedAt)
        XCTAssertFalse(l.groups[0].noQuiz)
        let s = l.groups[0].shortcuts[0]
        XCTAssertEqual(s.addedAt.timeIntervalSince1970, 1_794_816_000.123, accuracy: 0.01)
        XCTAssertNotNil(s.learnedAt)
        XCTAssertNil(s.removedAt)
        XCTAssertFalse(s.recheckDone)
    }

    func testListFromBefore0_8OpensWithEmptyPanel() throws {
        let l = try dec(#"{"version":1,"groups":[{"name":"Notes","colour":"blue","shortcuts":[]}]}"#)
        XCTAssertTrue(l.panel.headings.isEmpty)
        XCTAssertNil(l.panel.left)
    }

    // MARK: Versions

    func testNewerVersionIsKeptUntouchedAndNeverOverwritten() throws {
        let json = #"{"version":2,"groups":[{"name":"Notes","colour":"blue","shortcuts":[]}],"future":true}"#
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: store.file)
        let loaded = store.load(now: day(18))
        XCTAssertTrue(loaded.newerVersion)
        XCTAssertEqual(loaded.source, .file)
        XCTAssertEqual(loaded.library?.groups.map(\.name), ["Notes"])
        XCTAssertNil(loaded.setAside)
        XCTAssertEqual(try String(contentsOf: store.file), json)
        XCTAssertThrowsError(try store.save(lib("Mail"))) { XCTAssertEqual($0 as? LibraryStore.SaveError, .newerVersionOnDisk) }
        XCTAssertThrowsError(try store.replace(with: lib("Mail"), current: lib("Notes"))) {
            XCTAssertEqual($0 as? LibraryStore.SaveError, .newerVersionOnDisk)
        }
        XCTAssertEqual(try String(contentsOf: store.file), json)
    }

    // MARK: Changes made outside

    func testChangedOutsideIsKeptAndSaveGoesOn() throws {
        let first = try store.save(lib("Notes"), now: day(16), calendar: cal)
        XCTAssertNil(first.changedOutside)
        XCTAssertEqual(store.fingerprint(), first.fingerprint)
        let outside = Data(#"{"version":1,"groups":[{"name":"Mail","colour":"blue","shortcuts":[]}]}"#.utf8)
        try outside.write(to: store.file)
        let r = try store.save(lib("Notes", "Zed"), lastKnown: first.fingerprint, now: day(16, hour: 10), calendar: cal)
        let url = try XCTUnwrap(r.changedOutside)
        XCTAssertEqual(try Data(contentsOf: url), outside)
        XCTAssertTrue(url.lastPathComponent.hasPrefix("shortcuts-changed-outside-"))
        XCTAssertEqual(store.load().library?.groups.map(\.name), ["Notes", "Zed"])
        XCTAssertEqual(r.fingerprint, store.fingerprint())
        XCTAssertFalse(store.dailyCopyNames().contains { $0.contains("changed-outside") })
        // a second change in the same second never overwrites the first copy
        try outside.write(to: store.file)
        let r2 = try store.save(lib("Notes"), lastKnown: first.fingerprint, now: day(16, hour: 10), calendar: cal)
        XCTAssertNotEqual(r2.changedOutside, url)
    }

    func testMatchingFingerprintMakesNoOutsideCopy() throws {
        let first = try store.save(lib("Notes"), now: day(16), calendar: cal)
        let r = try store.save(lib("Notes", "Mail"), lastKnown: first.fingerprint, now: day(16, hour: 10), calendar: cal)
        XCTAssertNil(r.changedOutside)
        let names = try fm.contentsOfDirectory(atPath: folder.path)
        XCTAssertFalse(names.contains { $0.contains("changed-outside") })
        XCTAssertNil(LibraryStore(folder: folder.appendingPathComponent("none")).fingerprint())
    }

    // MARK: Safety copy

    func testSafetyCopyFailureLeavesTheListUntouched() throws {
        try store.save(lib("Notes"), now: day(16), calendar: cal)
        let before = try Data(contentsOf: store.file)
        try fm.createDirectory(at: store.backup.appendingPathComponent("x"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try store.save(lib("Notes", "Mail"), now: day(16, hour: 10), calendar: cal)) {
            XCTAssertEqual($0 as? LibraryStore.SaveError, .safetyCopyFailed)
        }
        XCTAssertEqual(try Data(contentsOf: store.file), before)
    }

    // MARK: Panel frame and colours

    func testFrameStaysFiniteAndInsideTheArea() {
        let narrow = PanelBox(x: 10, y: 20, width: 200, height: 100)
        let f = PanelRules.frame(TopPanel(), columns: 3, height: 500, area: narrow)
        XCTAssertEqual(f.width, 200); XCTAssertEqual(f.height, 100)
        XCTAssertEqual(f.x, 10); XCTAssertEqual(f.y, 20)
        let area = PanelBox(x: 0, y: 25, width: 1000, height: 700)
        for p in [TopPanel(left: -50, top: -9, width: -300), TopPanel(left: .nan, top: .nan, width: .nan),
                  TopPanel(left: .infinity, top: -.infinity, width: .infinity)] {
            let b = PanelRules.frame(p, columns: 2, height: 120, area: area)
            for v in [b.x, b.y, b.width, b.height] { XCTAssertTrue(v.isFinite) }
            XCTAssertGreaterThanOrEqual(b.x, area.x); XCTAssertGreaterThanOrEqual(b.y, area.y)
            XCTAssertLessThanOrEqual(b.x + b.width, area.x + area.width + 0.001)
            XCTAssertLessThanOrEqual(b.y + b.height, area.y + area.height + 0.001)
        }
    }

    func testNextColoursSkipUsedAndWrap() {
        XCTAssertEqual(PanelRules.nextColour(used: []), PanelRules.colours[0])
        XCTAssertEqual(PanelRules.nextColour(used: [PanelRules.colours[0]]), PanelRules.colours[1])
        XCTAssertEqual(PanelRules.nextColour(used: PanelRules.colours), PanelRules.colours[0])
        XCTAssertEqual(Rules.nextColour(used: [Rules.colours[0], "x"]), Rules.colours[1])
    }

    // MARK: Keys

    func testKeyCleaning() {
        XCTAssertEqual(Rules.cleanKeys("⌘⇧F"), "⌘ ⇧ F")
        XCTAssertEqual(Rules.keyParts("⌘⇧F"), ["⌘", "⇧", "F"])
        XCTAssertEqual(Rules.cleanKeys("fn"), "fn")
        XCTAssertEqual(Rules.keyParts("fn"), ["fn"])
        XCTAssertEqual(Rules.keyParts("⌘ 1…9"), ["⌘", "1…9"])
        XCTAssertEqual(Rules.cleanKeys("⌘ 1…9"), "⌘ 1…9")
    }
}
