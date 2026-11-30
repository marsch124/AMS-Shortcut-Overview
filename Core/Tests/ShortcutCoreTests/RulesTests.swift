import XCTest
@testable import ShortcutCore

final class RulesTests: XCTestCase {
    let day: TimeInterval = 86_400
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testTickHidesThenRechecksAfterTwoWeeksThenNoMoreRechecks() {
        var s = Shortcut(name: "Quick switcher", keys: "⌘ O")
        let g = { (s: Shortcut) in AppGroup(name: "Obsidian", colour: "purple", shortcuts: [s]) }
        XCTAssertEqual(Rules.visible(g(s), now: t0).count, 1)
        Rules.tick(&s, now: t0)
        XCTAssertEqual(Rules.visible(g(s), now: t0 + 13 * day).count, 0)
        XCTAssertEqual(Rules.status(s, now: t0 + 14 * day + 1), .recheck)
        Rules.tick(&s, now: t0 + 15 * day)
        XCTAssertEqual(Rules.visible(g(s), now: t0 + 400 * day).count, 0)
        Rules.bringBack(&s)
        XCTAssertEqual(Rules.status(s, now: t0), .learning)
    }

    func testRechecksShowFirst() {
        var a = Shortcut(name: "A", keys: "A"); Rules.tick(&a, now: t0)
        let b = Shortcut(name: "B", keys: "B")
        let g = AppGroup(name: "X", colour: "teal", shortcuts: [b, a])
        XCTAssertEqual(Rules.visible(g, now: t0 + 20 * day).map(\.name), ["A", "B"])
    }

    func testCountsTellTheListAndTheRemovedPageApart() {
        let g = { (name: String, n: Int) in
            AppGroup(name: name, colour: "teal", shortcuts: (0..<n).map { Shortcut(name: "S\($0)", keys: "A") })
        }
        var lib = ShortcutLibrary(groups: [g("One", 3), g("Two", 2)])
        XCTAssertEqual(Rules.countWords(lib.groups), "2 apps and 5 shortcuts")
        Rules.removeShortcut(lib.groups[0].shortcuts[0].id, in: &lib, now: t0)
        XCTAssertEqual(Rules.countWords(lib.groups), "2 apps and 4 shortcuts, plus 1 shortcut on the Removed page")
        Rules.removeGroup(lib.groups[1].id, in: &lib, now: t0)
        XCTAssertEqual(Rules.countWords(lib.groups), "1 app and 2 shortcuts, plus 1 app and 3 shortcuts on the Removed page")
        XCTAssertEqual(Rules.counts(lib.groups), Rules.Counts(apps: 1, shortcuts: 2, removedApps: 1, removedShortcuts: 3))
    }

    func testDraggingACardOntoAnotherTakesItsPlace() {
        var lib = ShortcutLibrary(groups: ["A", "B", "C", "D"].map { AppGroup(name: $0, colour: "blue", shortcuts: []) })
        let id = { (n: String) in lib.groups.first { $0.name == n }!.id }
        Rules.moveGroup(id("A"), onto: id("C"), in: &lib)
        XCTAssertEqual(lib.groups.map(\.name), ["B", "C", "A", "D"])
        Rules.moveGroup(id("D"), onto: id("B"), in: &lib)
        XCTAssertEqual(lib.groups.map(\.name), ["D", "B", "C", "A"])
        Rules.moveGroup(id("C"), onto: id("C"), in: &lib)
        XCTAssertEqual(lib.groups.map(\.name), ["D", "B", "C", "A"], "dropped on itself: nothing moves")
    }

    func testKeyPartsAndClean() {
        XCTAssertEqual(Rules.keyParts("⌘⇧F"), ["⌘", "⇧", "F"])
        XCTAssertEqual(Rules.keyParts("⌥ Space"), ["⌥", "Space"])
        XCTAssertEqual(Rules.cleanKeys("  ⌘  ⇧f "), "⌘ ⇧ F")
    }

    func testNextColourAndTolerantDecoding() throws {
        XCTAssertEqual(Rules.nextColour(used: ["purple", "coral"]), "teal")
        let lib = try ShortcutLibrary.decode(Data(#"{"groups":[{"name":"Obsidian","shortcuts":[{"name":"X","keys":"⌘ O","extra":1}]}]}"#.utf8))
        XCTAssertEqual(lib.groups[0].colour, "purple")
        XCTAssertEqual(lib.groups[0].shortcuts[0].keys, "⌘ O")
    }

    func testTodaysPickSameAllDayNewNextDayRechecksFirst() {
        var list = (0..<8).map { i in
            Shortcut(id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(i)")!, name: "S\(i)", keys: "A")
        }
        Rules.tick(&list[5], now: t0 - 20 * day)
        let g = AppGroup(name: "X", colour: "teal", shortcuts: list)
        let morning = Rules.ordered(g, now: t0, daily: true).map(\.name)
        let later = Rules.ordered(g, now: t0 + 3600, daily: true).map(\.name)
        let tomorrow = Rules.ordered(g, now: t0 + day, daily: true).map(\.name)
        XCTAssertEqual(morning, later)
        XCTAssertNotEqual(morning, tomorrow)
        XCTAssertEqual(morning.first, "S5")
        XCTAssertEqual(Set(morning).count, 8)
        XCTAssertEqual(Rules.ordered(g, now: t0, daily: false).map(\.name), ["S5", "S0", "S1", "S2", "S3", "S4", "S6", "S7"])
    }

    func testLearnedThisWeekCountsOnlyTheCurrentWeek() {
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 2; cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let wed = cal.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 12))!
        let mon = cal.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 0, minute: 5))!
        let lastSun = cal.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 23))!
        let g = AppGroup(name: "A", colour: "blue", shortcuts: [
            Shortcut(name: "a", keys: "A", learnedAt: mon),
            Shortcut(name: "b", keys: "B", learnedAt: wed, recheckDone: true),
            Shortcut(name: "c", keys: "C", learnedAt: lastSun),
            Shortcut(name: "d", keys: "D")])
        XCTAssertEqual(Rules.learnedThisWeek([g], now: wed, calendar: cal), 2)
    }

    func testAddReadyMadeSkipsExistingNameAndAvoidsTakenColour() {
        var lib = ShortcutLibrary(groups: [AppGroup(name: "obsidian", colour: "blue", shortcuts: [Shortcut(name: "x", keys: "X")])])
        let finder = AppGroup(name: "Finder", colour: "blue", shortcuts: [Shortcut(name: "New window", keys: "⌘ N", learnedAt: t0)])
        XCTAssertFalse(Rules.addReadyMade(AppGroup(name: "Obsidian", colour: "purple"), to: &lib))
        XCTAssertTrue(Rules.addReadyMade(finder, to: &lib))
        XCTAssertFalse(Rules.addReadyMade(finder, to: &lib))
        XCTAssertEqual(lib.groups.count, 2)
        XCTAssertEqual(lib.groups[1].colour, "purple")
        XCTAssertNil(lib.groups[1].shortcuts[0].learnedAt)
        XCTAssertNotEqual(lib.groups[1].shortcuts[0].id, finder.shortcuts[0].id)
    }

    // MARK: 0.4 — Removed, weeks in a row, rows of cards

    func testRemovedShortcutAndAppAreHiddenNotDeletedAndComeBackAsTheyWere() {
        var a = Shortcut(name: "A", keys: "A"); Rules.tick(&a, now: t0)
        let b = Shortcut(name: "B", keys: "B")
        var lib = ShortcutLibrary(groups: [AppGroup(name: "Finder", colour: "blue", shortcuts: [a, b]),
                                           AppGroup(name: "Mail", colour: "pink", shortcuts: [Shortcut(name: "C", keys: "C")])])
        Rules.removeShortcut(b.id, in: &lib, now: t0)
        XCTAssertEqual(Rules.active(lib.groups)[0].shortcuts.map(\.name), ["A"])
        XCTAssertEqual(Rules.removedShortcuts(lib.groups)[0].shortcuts.map(\.name), ["B"])
        XCTAssertEqual(lib.groups[0].shortcuts.count, 2, "nothing is deleted")
        Rules.bringBackShortcut(b.id, in: &lib)
        XCTAssertTrue(Rules.removedShortcuts(lib.groups).isEmpty)

        let finder = lib.groups[0].id
        Rules.removeGroup(finder, in: &lib, now: t0)
        XCTAssertEqual(Rules.active(lib.groups).map(\.name), ["Mail"])
        XCTAssertEqual(Rules.removedApps(lib.groups).first?.shortcuts.count, 2)
        lib.groups[1].colour = "blue"                      // Mail takes Finder's colour meanwhile
        Rules.bringBackGroup(finder, in: &lib)
        XCTAssertEqual(Rules.active(lib.groups).map(\.name), ["Finder", "Mail"])
        XCTAssertEqual(lib.groups[0].shortcuts[0].learnedAt, t0, "learned state kept")
        XCTAssertEqual(lib.groups[0].colour, "purple", "next free colour instead of a clash")
    }

    func testReadyMadeBringsARemovedAppBackInsteadOfASecondCopy() {
        var mine = Shortcut(name: "My own", keys: "⌘ J"); Rules.tick(&mine, now: t0)
        var lib = ShortcutLibrary(groups: [AppGroup(name: "Safari", colour: "green", shortcuts: [mine])])
        Rules.removeGroup(lib.groups[0].id, in: &lib, now: t0)
        let ready = AppGroup(name: "Safari", colour: "green", shortcuts: [Shortcut(name: "New tab", keys: "⌘ T")])
        XCTAssertTrue(Rules.addReadyMade(ready, to: &lib))
        XCTAssertEqual(lib.groups.count, 1)
        XCTAssertEqual(Rules.active(lib.groups)[0].shortcuts.map(\.name), ["My own"])
        XCTAssertEqual(lib.groups[0].shortcuts[0].learnedAt, t0)
    }

    func testAnAppWithEveryShortcutRemovedIsOffTheListAndComesBackWhole() {
        let a = Shortcut(name: "A", keys: "A")
        var lib = ShortcutLibrary(groups: [AppGroup(name: "X", colour: "teal", shortcuts: [a])])
        Rules.removeShortcut(a.id, in: &lib, now: t0)
        XCTAssertTrue(Rules.active(lib.groups).isEmpty)
        Rules.bringBackGroup(lib.groups[0].id, in: &lib)
        XCTAssertEqual(Rules.active(lib.groups)[0].shortcuts.count, 1)
    }

    func testMoveStepsOverRemovedApps() {
        let one = { (n: String) in AppGroup(name: n, colour: "blue", shortcuts: [Shortcut(name: n, keys: "A")]) }
        var lib = ShortcutLibrary(groups: [one("A"), one("B"), one("C")])
        Rules.removeGroup(lib.groups[1].id, in: &lib, now: t0)
        Rules.moveGroup(lib.groups[0].id, by: 1, in: &lib)
        XCTAssertEqual(Rules.active(lib.groups).map(\.name), ["C", "A"])
        XCTAssertEqual(lib.groups.count, 3)
        Rules.moveGroup(lib.groups[0].id, by: -1, in: &lib)   // already first: stays
        XCTAssertEqual(Rules.active(lib.groups).map(\.name), ["C", "A"])
    }

    func testWeeksInARow() {
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 2; cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let d = { (m: Int, day: Int) in cal.date(from: DateComponents(year: 2026, month: m, day: day, hour: 12))! }
        let g = { (dates: [Date]) in AppGroup(name: "A", colour: "blue", shortcuts: dates.map { Shortcut(name: "s", keys: "A", learnedAt: $0) }) }
        let wed = d(11, 18)                                    // week of Mon 16 Nov 2026
        XCTAssertEqual(Rules.weekStreak([g([])], now: wed, calendar: cal), 0)
        XCTAssertEqual(Rules.weekStreak([g([d(11, 17)])], now: wed, calendar: cal), 1)
        // 17 Nov, 9 Nov (Mon), 8 Nov (Sun) and 28 Oct fall in four weeks one after the other.
        XCTAssertEqual(Rules.weekStreak([g([d(11, 17), d(11, 9), d(11, 8), d(10, 28)])], now: wed, calendar: cal), 4)
        // Nothing yet this week: last week's run still counts.
        XCTAssertEqual(Rules.weekStreak([g([d(11, 12), d(11, 3)])], now: wed, calendar: cal), 2)
        // A full week with nothing ends the run.
        XCTAssertEqual(Rules.weekStreak([g([d(11, 3), d(10, 28)])], now: wed, calendar: cal), 0)
        XCTAssertEqual(Rules.weekStreak([g([d(11, 17), d(11, 3)])], now: wed, calendar: cal), 1)
    }

    func testLastFourWeeksCountsPerMondayWeekOldestFirst() {
        var cal = Rules.mondayWeeks; cal.timeZone = TimeZone(identifier: "Europe/Stockholm")!
        let d = { (m: Int, day: Int) in cal.date(from: DateComponents(year: 2026, month: m, day: day, hour: 12))! }
        let g = AppGroup(name: "A", colour: "blue", shortcuts: [
            d(11, 30), d(11, 30),          // Mon 30 Nov: this week
            d(11, 29),                     // Sun 29 Nov: last week
            d(11, 9),                      // three weeks back
            d(11, 1),                      // five weeks back: left out
        ].map { Shortcut(name: "s", keys: "A", learnedAt: $0) } + [Shortcut(name: "n", keys: "N")])
        XCTAssertEqual(Rules.weekCounts([g], now: d(12, 3), calendar: cal), [1, 0, 1, 2])
        XCTAssertEqual(Rules.weekCounts([], now: d(12, 3), calendar: cal), [0, 0, 0, 0])
    }

    func testCardsThatDoNotFitGoToARowAboveAndTheFirstKeepTheirPlace() {
        XCTAssertEqual(Rules.cardsPerRow(width: 1700), 6)      // 16-inch MacBook Pro
        XCTAssertEqual(Rules.cardsPerRow(width: 1484), 5)      // 14-inch
        XCTAssertEqual(Rules.cardsPerRow(width: 100), 1)
        XCTAssertEqual(Rules.cardRows([1, 2, 3, 4, 5], perRow: 6), [[1, 2, 3, 4, 5]])
        XCTAssertEqual(Rules.cardRows([1, 2, 3, 4, 5, 6, 7, 8], perRow: 6), [[1, 2, 3, 4, 5, 6], [7, 8]])
        XCTAssertEqual(Rules.cardRows([Int](), perRow: 6).count, 0)
    }

    func testOfTwoCopiesTheEarlierOneStays() {
        let first = OneCopy.Copy(started: 100.0, pid: 900)
        let second = OneCopy.Copy(started: 100.2, pid: 120)
        // Exactly one of two copies that see each other stays: the earlier one, whatever its process number.
        XCTAssertFalse(OneCopy.mustQuit(me: first, others: [second]))
        XCTAssertTrue(OneCopy.mustQuit(me: second, others: [first]))
        // Started in the very same instant: the smaller process number stays.
        let twin = OneCopy.Copy(started: 100.0, pid: 901)
        XCTAssertFalse(OneCopy.mustQuit(me: first, others: [twin]))
        XCTAssertTrue(OneCopy.mustQuit(me: twin, others: [first]))
        // Alone: stays.
        XCTAssertFalse(OneCopy.mustQuit(me: first, others: []))
    }

    func testTheKeepersStartOrder() {
        let order = Keeper.plist(executable: "/Users/m/Applications/AMS Shortcut Overview.app/Contents/MacOS/AMS Shortcut Overview",
                                 bundleID: "com.schabbauer.AMSShortcutOverview")
        XCTAssertEqual(order["Label"] as? String, "com.schabbauer.AMSShortcutOverview.keeper")
        XCTAssertEqual(order["ProgramArguments"] as? [String],
                       ["/Users/m/Applications/AMS Shortcut Overview.app/Contents/MacOS/AMS Shortcut Overview", "--keeper"])
        // Opened at login, and again after an unexpected stop — but not after Quit.
        XCTAssertEqual(order["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(order["KeepAlive"] as? [String: Bool], ["SuccessfulExit": false])
        // A copy opened by hand gives way to the keeper only while Open at login is on.
        XCTAssertTrue(Keeper.handsOver(wanted: true, openedByKeeper: false, plain: false, inApplications: true))
        XCTAssertFalse(Keeper.handsOver(wanted: false, openedByKeeper: false, plain: false, inApplications: true))
        XCTAssertFalse(Keeper.handsOver(wanted: true, openedByKeeper: true, plain: false, inApplications: true))
        XCTAssertFalse(Keeper.handsOver(wanted: true, openedByKeeper: false, plain: true, inApplications: true))
        XCTAssertFalse(Keeper.handsOver(wanted: true, openedByKeeper: false, plain: false, inApplications: false))
    }

    func testAlfredIsReadyMade() throws {
        // 0.7: Alfred is a ready-made app with 8 shortcuts, each with keys.
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../App/Resources/Starter.json").standardized
        let lib = try ShortcutLibrary.decode(Data(contentsOf: url))
        let alfred = try XCTUnwrap(lib.groups.first { $0.name == "Alfred" })
        XCTAssertEqual(alfred.shortcuts.count, 8)
        XCTAssertTrue(alfred.shortcuts.allSatisfy { !$0.keys.isEmpty })
    }

    func testQuizCanBeOffForOneCard() throws {
        // 0.7.1: one card can always show its keys while Quiz me is on for the others.
        var alfred = AppGroup(name: "Alfred", colour: "pink")
        let finder = AppGroup(name: "Finder", colour: "blue")
        XCTAssertTrue(Rules.quizzes(alfred, quizOn: true))
        alfred.noQuiz = true
        XCTAssertFalse(Rules.quizzes(alfred, quizOn: true))
        XCTAssertTrue(Rules.quizzes(finder, quizOn: true))
        XCTAssertFalse(Rules.quizzes(finder, quizOn: false))
        // Kept in the file, and an older file without it reads as "quiz on".
        let lib = ShortcutLibrary(groups: [alfred])
        let back = try ShortcutLibrary.decode(JSONEncoder().encode(lib))
        XCTAssertEqual(back.groups.first?.noQuiz, true)
        let old = try ShortcutLibrary.decode(Data(#"{"groups":[{"name":"Mail","colour":"pink"}]}"#.utf8))
        XCTAssertEqual(old.groups.first?.noQuiz, false)
    }
}
