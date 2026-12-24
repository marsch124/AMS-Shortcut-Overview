import SwiftUI
import AppKit
import ServiceManagement
import ShortcutCore

@main
struct AMSShortcutOverviewApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        // SwiftUI needs one scene, but its own Settings window would be empty (0.9.5 fix: ⌘ , or the app
        // menu's "Settings…" opened a blank "AMS Shortcut Overview Settings" window). Both now open the
        // app's own window on its Settings page.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { AppDelegate.shared.openPage("settings") }
                        .keyboardShortcut(",", modifiers: .command)
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static private(set) var shared: AppDelegate!
    /// Made on first use, so a second copy that is about to quit never opens (or rewrites) the list.
    lazy var model = AppModel.shared
    var desktop: DesktopController?
    var topPanel: TopPanelController?
    private var statusItem: NSStatusItem!
    private(set) var manageWindow: NSWindow?
    private(set) var editorWindow: NSWindow?
    /// Picture mode (--snapshots): windows are drawn but never shown on the screen.
    var pictureMode = false
    private var stopSignal: DispatchSourceSignal?
    private var hotKey: HotKey?

    override init() { super.init(); AppDelegate.shared = self }

    func applicationDidFinishLaunching(_ note: Notification) {
        // For checks: proves every part of How it works (pictures day + night, every numbered line has its circle and
        // the other way round), then quits. Prints "problems: 0" when all is well. Never touches the list or the keeper.
        if CommandLine.arguments.contains("--guide-check") {
            var problems = 0
            for section in Guide.howItWorks {
                if let name = section.picture {
                    for dark in [false, true] where GuidePicture.image(name, dark: dark) == nil {
                        print("missing picture: \(name) \(dark ? "night" : "day")"); problems += 1
                    }
                }
                for issue in GuideCheck.problems(lineNumbers: section.lines.compactMap(\.n), circleNumbers: section.marks.map(\.n)) {
                    print("\(section.title): \(issue)"); problems += 1
                }
            }
            print("parts: \(Guide.howItWorks.count), with a picture: \(Guide.howItWorks.filter { $0.picture != nil }.count), problems: \(problems)")
            NSApp.terminate(nil)
            return
        }
        // On a test list the app stands apart: no one-copy rule, no keeper.
        if AppModel.testFolder == nil {
            // Only one copy in the menu bar: the one that started first stays. (Before, two copies that started in
            // the same moment each saw the other and both quit.)
            if KeeperJob.mustQuitForEarlierCopy() {
                NSApp.terminate(nil)
                return
            }
            // "Open at login" is on: the app runs as the keeper's copy, so the Mac opens it again when it stops
            // unexpectedly. A copy opened by hand, or by the Mac's login list, gives way to that copy.
            KeeperJob.rememberWish()
            if Keeper.handsOver(wanted: KeeperJob.wanted, openedByKeeper: KeeperJob.openedByKeeper,
                                plain: KeeperJob.plain, inApplications: KeeperJob.inApplications) {
                if KeeperJob.handOver() {
                    NSApp.terminate(nil)
                    return
                }
            } else if KeeperJob.openedByKeeper {
                KeeperJob.writeFile()
            }
            // A polite stop from outside (the Mac shutting down, an update) ends the app cleanly, like Quit.
            signal(SIGTERM, SIG_IGN)
            let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
            stop.setEventHandler { NSApp.terminate(nil) }
            stop.resume()
            stopSignal = stop
        }
        // A saved place in the menu bar (pt from the right edge): between Mic Check (177) and
        // Deck Mate (266), right of Tidy Bar's line, so it always shows and never sits behind the notch.
        let placeKey = "NSStatusItem Preferred Position shortcutOverview"
        if UserDefaults.standard.object(forKey: placeKey) == nil { UserDefaults.standard.set(222, forKey: placeKey) }
        statusItem = NSStatusBar.system.statusItem(withLength: 18)   // 0.10.1: as wide as the picture; the square was 22, with 2 empty points on each side
        statusItem.autosaveName = "shortcutOverview"
        statusItem.button?.image = keysMenuBarImage()
        statusItem.button?.setAccessibilityLabel("AMS Shortcut Overview")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        desktop = DesktopController(model: model)
        AppIcons.preload { [weak self] in self?.model.objectWillChange.send(); self?.desktop?.refresh(); self?.topPanel?.refresh() }
        topPanel = TopPanelController(model: model)
        hotKey = HotKey { [weak self] in self?.desktop?.toggleOnTop() }
        // On a test list the app shows as a normal app (Dock icon), so click checks can find it.
        if AppModel.testFolder != nil { NSApp.setActivationPolicy(.regular) }

        if AppModel.testFolder == nil, !UserDefaults.standard.bool(forKey: "didFirstStart") {
            UserDefaults.standard.set(true, forKey: "didFirstStart")
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: KeeperJob.wantedKey)
            KeeperJob.writeFile()
        }
        // For checks, on a test list only: draws every screen of the guide with invented values, then quits.
        // Used by Tools/guide-pictures.py:  --snapshots <folder> [--scale 3] [--prefix quiz-] [--only cards]
        if AppModel.testFolder != nil, let i = CommandLine.arguments.firstIndex(of: "--snapshots"),
           i + 1 < CommandLine.arguments.count {
            pictureMode = true
            let args = CommandLine.arguments
            func value(_ name: String) -> String? {
                guard let j = args.firstIndex(of: name), j + 1 < args.count else { return nil }
                return args[j + 1]
            }
            let folder = URL(fileURLWithPath: args[i + 1], isDirectory: true)
            let scale = CGFloat(Double(value("--scale") ?? "3") ?? 3)
            Task { @MainActor in
                await PictureMode.run(folder: folder, scale: scale, prefix: value("--prefix") ?? "", onlyCards: value("--only") == "cards")
                NSApp.terminate(nil)
            }
            return
        }
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass),
                                                     andEventID: AEEventID(kAEGetURL))
    }

    // MARK: Menu bar menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if model.saveProblem != nil {
            let warn = NSMenuItem(title: "Could not save your list", action: #selector(openManage), keyEquivalent: "")
            warn.target = self
            warn.attributedTitle = NSAttributedString(string: "Could not save your list",
                                                      attributes: [.foregroundColor: NSColor.systemRed])
            warn.image = Mark.warning.menuImage(tint: .systemRed)
            menu.addItem(warn)
            menu.addItem(.separator())
        }
        menu.addItem(item("Add shortcut…", #selector(addShortcut), key: "n", mark: .add))
        menu.addItem(item("Shortcuts and settings…", #selector(openManage), key: ",", mark: .settings))
        menu.addItem(.separator())
        let top = item(desktop?.onTop == true ? "Send cards back to the desktop" : "Show cards in front of all windows",
                       #selector(toggleOnTop), key: "k")
        top.keyEquivalentModifierMask = [.control, .option]
        top.image = (desktop?.onTop == true ? Mark.cardsDesktop : Mark.cardsFront).menuImage()
        menu.addItem(top)
        let show = item("Show cards on the desktop", #selector(toggleCards), mark: .cardsDesktop)
        show.state = model.showCards ? .on : .off
        menu.addItem(show)
        let panelLine = item("Martin's Top Panel", #selector(togglePanel), mark: .cardsFront)
        panelLine.state = model.showPanel && !model.panel.headings.isEmpty ? .on : .off
        menu.addItem(panelLine)
        let daily = item("Today's shortcuts", #selector(toggleDaily), mark: .today)
        daily.state = model.dailyPick ? .on : .off
        menu.addItem(daily)
        let quiz = item("Quiz me", #selector(toggleQuiz), mark: .quiz)
        quiz.state = model.quiz ? .on : .off
        menu.addItem(quiz)
        menu.addItem(.separator())
        let week = NSMenuItem(title: "Learned this week: \(model.learnedThisWeek)\(model.streakWords)", action: nil, keyEquivalent: "")
        week.isEnabled = false
        week.image = Mark.learned.menuImage()
        menu.addItem(week)
        let counts = model.lastWeeks
        let weeks = NSMenuItem(title: "Last 4 weeks: \(counts.map(String.init).joined(separator: " · ")), this week last",
                               action: nil, keyEquivalent: "")
        weeks.isEnabled = false
        weeks.image = weekBarsImage(counts)
        weeks.setAccessibilityIdentifier("lastFourWeeks")
        menu.addItem(weeks)
        let v = NSMenuItem(title: "Version \(Guide.version)", action: nil, keyEquivalent: "")
        v.isEnabled = false
        v.image = Mark.version.menuImage()
        menu.addItem(v)
        menu.addItem(item("Quit AMS Shortcut Overview", #selector(quit), key: "q", mark: .quit))
    }

    /// Four tiny bars, one per week (oldest left, this week right); an empty week is a dot.
    private func weekBarsImage(_ counts: [Int]) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { rect in
            let top = max(1, counts.max() ?? 1)
            let ctx = NSGraphicsContext.current!.cgContext
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineWidth(2.2)
            ctx.setLineCap(.round)
            for (i, n) in counts.enumerated() {
                let x = 2.5 + CGFloat(i) * 3.7
                let h = n == 0 ? 0 : 1.5 + 10.5 * CGFloat(n) / CGFloat(top)
                ctx.move(to: CGPoint(x: x, y: 14))
                ctx.addLine(to: CGPoint(x: x, y: 14 - h))
            }
            ctx.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func item(_ title: String, _ action: Selector, key: String = "", mark: Mark? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        i.image = mark?.menuImage()
        return i
    }

    @objc private func addShortcut() { openEditor(shortcut: nil, appName: "") }
    @objc private func toggleCards() { model.showCards.toggle(); desktop?.refresh() }
    /// No heading yet: opens the Top panel page to make one. Otherwise shows or hides the panel.
    @objc private func togglePanel() {
        if model.panel.headings.isEmpty { openPage("toppanel"); return }
        model.showPanel.toggle(); topPanel?.refresh()
    }
    @objc private func toggleOnTop() { desktop?.toggleOnTop() }
    @objc private func toggleDaily() { model.dailyPick.toggle(); desktop?.refresh() }
    @objc private func toggleQuiz() { model.quiz.toggle(); desktop?.refresh() }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Windows

    @objc func openManage() {
        // 0.10: a window never opens under the dim layer: the cards go back first.
        if desktop?.onTop == true { desktop?.setOnTop(false) }
        if manageWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: ManageView(model: model)))
            w.title = "AMS Shortcut Overview"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            manageWindow = w
        }
        if let w = manageWindow { keepOnScreen(w) }
        if pictureMode { manageWindow?.alphaValue = 0; manageWindow?.ignoresMouseEvents = true }
        else { NSApp.activate(ignoringOtherApps: true) }
        manageWindow?.makeKeyAndOrderFront(nil)
    }

    /// Never let the window run off the right (or any) edge of the screen.
    private func keepOnScreen(_ w: NSWindow) {
        w.layoutIfNeeded()
        guard let area = (w.screen ?? NSScreen.screens.first)?.visibleFrame else { return }
        var f = w.frame
        f.size.width = min(f.width, area.width)
        f.size.height = min(f.height, area.height)
        if f.maxX > area.maxX || f.minX < area.minX || f.maxY > area.maxY || f.minY < area.minY {
            f.origin.x = area.midX - f.width / 2
            f.origin.y = area.midY - f.height / 2
        }
        w.setFrame(f, display: true)
    }

    /// Opens the window on one page: "toppanel", "settings", "shortcuts"…
    func openPage(_ name: String) {
        openManage()
        NotificationCenter.default.post(name: .showPage, object: name)
    }

    func openEditor(shortcut: Shortcut?, appName: String) {
        if desktop?.onTop == true { desktop?.setOnTop(false) }
        editorWindow?.close()
        let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        let view = EditorView(model: model, original: shortcut, appName: appName) { [weak w] in w?.close() }
        w.contentViewController = NSHostingController(rootView: view)
        w.title = shortcut == nil ? "New shortcut" : "Change shortcut"
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.center()
        editorWindow = w
        if pictureMode { w.alphaValue = 0; w.ignoresMouseEvents = true }
        else { NSApp.activate(ignoringOtherApps: true) }
        w.makeKeyAndOrderFront(nil)
    }

    // MARK: Links for checks: amsshortcuts://settings | add | day | night | system | snapshot

    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let host = URL(string: s)?.host else { return }
        // Links that change a switch, the look or write files are for checks only: they work on a test
        // list, never in the normal app (any web page or app can call a link).
        // (quizOn/quizOff stay open: his Alfred keywords "keysquiz"/"keysquizoff" use them.)
        let checksOnly: Set<String> = ["export", "bringin", "dailyOn", "dailyOff",
                                       "day", "night", "system", "snapshot"]
        if checksOnly.contains(host), AppModel.testFolder == nil { return }
        switch host {
        case "settings": openManage()
        case "ontop": desktop?.toggleOnTop()   // also the Alfred keyword "keys"
        case "back": desktop?.setOnTop(false)
        case "export":   // for checks: writes an export next to the pictures, without the Save window
            let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("com.schabbauer.AMSShortcutOverview", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            model.export(to: dir.appendingPathComponent("export-check.json"))
        case "bringin":   // for checks: offers the file the "export" link wrote, without the Open window
            let file = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("com.schabbauer.AMSShortcutOverview/export-check.json")
            openManage()
            NotificationCenter.default.post(name: .showPage, object: "settings")
            model.offerList(at: file)
        case "removed", "learned", "shortcuts", "settings-page", "guide", "news", "toppanel":
            openManage()
            NotificationCenter.default.post(name: .showPage, object: host == "settings-page" ? "settings" : host)
        case "dailyOn", "dailyOff": model.dailyPick = host == "dailyOn"; desktop?.refresh()
        case "quizOn", "quizOff": model.quiz = host == "quizOn"; desktop?.refresh()
        case "add": openEditor(shortcut: nil, appName: "")
        case "day", "night", "system":
            model.look = host
            desktop?.refresh()
            let app: NSAppearance? = host == "day" ? NSAppearance(named: .aqua)
                : host == "night" ? NSAppearance(named: .darkAqua) : nil
            NSApp.appearance = app
        case "snapshot":
            let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("com.schabbauer.AMSShortcutOverview", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            desktop?.snapshot(to: dir.appendingPathComponent("cards-\(model.look).png"))
            topPanel?.snapshot(to: dir.appendingPathComponent("toppanel-\(model.look).png"))
            for (name, w) in [("manage", manageWindow), ("editor", editorWindow)] {
                guard let w, w.isVisible, let v = w.contentView,
                      let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: dir.appendingPathComponent("\(name)-\(model.look).png"))
            }
        default: break
        }
    }
}

extension Notification.Name {
    /// For checks: amsshortcuts://removed | learned | shortcuts opens the window on that page.
    static let showPage = Notification.Name("showPage")
}
