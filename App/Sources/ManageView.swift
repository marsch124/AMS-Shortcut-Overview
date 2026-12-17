import SwiftUI
import ServiceManagement
import ShortcutCore

/// The window behind the menu bar icon: shortcuts, learned list, look, guide, what's new.
struct ManageView: View {
    @ObservedObject var model: AppModel
    @State private var page = "shortcuts"

    var body: some View {
        VStack(spacing: 6) {
            if let problem = model.saveProblem {
                Text(problem).font(.callout).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("saveProblem")
            }
            if let notice = model.restoreNotice {
                HStack(alignment: .top) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.secondary)
                    Text(notice).font(.callout).foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("OK") { model.restoreNotice = nil }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12)))
                .accessibilityIdentifier("restoreNotice")
            }
            pages
        }
        .padding(12)
        .frame(width: 700, height: 520)
        .accessibilityIdentifier("manageWindow")
        .onReceive(NotificationCenter.default.publisher(for: .showPage)) { note in
            if let name = note.object as? String { page = name }
        }
    }

    private var pages: some View {
        TabView(selection: $page) {
            ShortcutsPage(model: model).tabItem { Text("Shortcuts") }.tag("shortcuts")
            TopPanelPage(model: model).tabItem { Text("Martin's Top Panel") }.tag("toppanel")
            LearnedPage(model: model).tabItem { Text("Learned") }.tag("learned")
            RemovedPage(model: model).tabItem { Text("Removed") }.tag("removed")
            LookPage(model: model).tabItem { Text("Settings") }.tag("settings")
            GuidePage(sections: Guide.howItWorks).tabItem { Text("How it works") }.tag("guide")
            NewsPage().tabItem { Text("What's new") }.tag("news")
        }
    }
}

// MARK: Shortcuts

struct ShortcutsPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            CardBoard(model: model)
            List {
                ForEach(model.groups) { g in
                    Section {
                        ForEach(g.shortcuts) { s in
                            HStack(spacing: 8) {
                                Text(s.name)
                                Spacer()
                                Text(statusText(s)).font(.caption).foregroundStyle(.secondary)
                                let c = CardColours.of(g.colour, dark: false)
                                KeyCaps(keys: s.keys, fill: c.fill, text: c.title)
                                Button("Change") { AppDelegate.shared.openEditor(shortcut: s, appName: g.name) }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(CardColours.accent(g.colour))
                            }
                        }
                    } header: {
                        GroupHeader(model: model, group: g)
                    }
                }
            }
            .accessibilityIdentifier("shortcutList")
            HStack {
                Text("Version \(Guide.version)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Menu("Add ready-made app") {
                    ForEach(model.readyMadeMissing) { g in
                        Button("\(g.name) (\(g.shortcuts.count) shortcuts)") { model.addReadyMade(g) }
                    }
                }
                .fixedSize()
                .disabled(model.readyMadeMissing.isEmpty)
                .help(model.readyMadeMissing.isEmpty ? "Every ready-made app is on your list already" : "Add a card with 8 checked shortcuts")
                .accessibilityIdentifier("addReadyMade")
                Button("Add shortcut") { AppDelegate.shared.openEditor(shortcut: nil, appName: "") }
                    .buttonStyle(.borderedProminent)
                    .tint(CardColours.button("purple"))
                    .accessibilityIdentifier("addShortcut")
            }
        }
    }

    private func statusText(_ s: Shortcut) -> String {
        switch model.status(s) {
        case .learning: return ""
        case .recheck: return "Still know it?"
        case .learned: return "Learned"
        }
    }
}

struct GroupHeader: View {
    @ObservedObject var model: AppModel
    let group: AppGroup
    @State private var askRemove = false

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(CardColours.accent(group.colour)).frame(width: 12, height: 12)
            Text(group.name).font(.headline).foregroundStyle(CardColours.accent(group.colour))
            Spacer()
            ColourMenu(colour: group.colour, names: CardColours.names) { model.setColour($0, group: group.id) }
                .accessibilityIdentifier("colourMenu-\(group.name)")
            Toggle("Quiz me", isOn: Binding(get: { !group.noQuiz }, set: { model.setQuiz($0, group: group.id) }))
                .toggleStyle(.checkbox)
                .disabled(!model.quiz)
                .help(model.quiz ? "Untick to always show this card's keys" : "Quiz me is off for all cards (Settings)")
                .accessibilityIdentifier("quizApp-\(group.name)")
            Button("Remove") { askRemove = true }.buttonStyle(.bordered).controlSize(.small)
                .help("Moves this card to the Removed page. You can bring it back from there.")
                .accessibilityIdentifier("removeApp-\(group.name)")
        }
        .font(.subheadline).controlSize(.small)   // 0.9.4: Colour, Quiz me and Remove are all Apple's small controls, one text size
        .confirmationDialog("Remove \(group.name) from the desktop?", isPresented: $askRemove) {
            Button("Remove") { model.removeGroup(group.id) }
                .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The card and its \(group.shortcuts.count) shortcuts move to the Removed page. Bring them back from there any time.")
        }
    }
}

// MARK: Card board (drag and drop)

/// The cards as they sit on the desktop, in the same rows (bottom row at the bottom).
/// Drag a card onto another to put it in that card's place.
struct CardBoard: View {
    @ObservedObject var model: AppModel
    @State private var target: UUID?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let rows = Rules.cardRows(model.visibleGroups, perRow: model.cardsPerRow)
        VStack(spacing: 4) {
            Text("≡ Drag a card onto another to put it there. The rows are the same as on your desktop.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(Array(rows.enumerated().reversed()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    ForEach(row) { g in tile(g) }
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
        .accessibilityIdentifier("cardBoard")
    }

    private func tile(_ g: AppGroup) -> some View {
        let c = CardColours.of(g.colour, dark: scheme == .dark)
        return HStack(spacing: 5) {
            Text("≡").foregroundStyle(c.title.opacity(0.6))
            Text(g.name).font(.subheadline.weight(.semibold)).foregroundStyle(c.title).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 7).padding(.vertical, 5)
        .frame(maxWidth: 164)
        .background(RoundedRectangle(cornerRadius: 6).fill(c.fill))
        .overlay(RoundedRectangle(cornerRadius: 6)
            .stroke(CardColours.accent(g.colour), lineWidth: target == g.id ? 2 : 0))
        .contentShape(Rectangle())
        .draggable(g.id.uuidString) {
            Text(g.name).font(.callout.weight(.semibold)).padding(6)
                .background(RoundedRectangle(cornerRadius: 6).fill(c.fill))
        }
        .dropDestination(for: String.self) { items, _ in
            guard let s = items.first, let id = UUID(uuidString: s) else { return false }
            model.moveGroup(id, onto: g.id)
            return true
        } isTargeted: { on in
            if on { target = g.id } else if target == g.id { target = nil }
        }
        .help("Drag onto another card to put \(g.name) there")
        .accessibilityIdentifier("boardCard-\(g.name)")
    }
}

// MARK: Learned

struct LearnedPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let groups = model.groups.filter { g in g.shortcuts.contains { model.status($0) == .learned } }
        if groups.isEmpty {
            VStack(spacing: 6) {
                Text("Nothing learned yet").font(.headline)
                Text("Tick a shortcut on a desktop card when you know it. It moves here, and comes back once after two weeks to check you still know it.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 380)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 6) {
            (Text(Image(nsImage: Mark.learned.menuImage())).baselineOffset(-2) + Text(" This week: \(model.learnedThisWeek) learned · \(model.learnedInAll) learned in all"))
                .font(.callout).foregroundStyle(CardColours.accent("green"))
                .accessibilityIdentifier("learnedThisWeek")
            if model.weekStreak >= 2 {
                HStack(spacing: 2) {
                    ForEach(0..<min(model.weekStreak, 12), id: \.self) { _ in
                        Image(nsImage: Mark.learned.menuImage())
                    }
                    if model.weekStreak > 12 { Text("and \(model.weekStreak - 12) more").font(.caption) }
                    Text("\(model.weekStreak) weeks in a row").font(.caption).padding(.leading, 4)
                }
                .foregroundStyle(CardColours.accent("green"))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("weekStreakTrophies")
            }
            List {
                ForEach(groups) { g in
                    Section {
                        ForEach(g.shortcuts.filter { model.status($0) == .learned }) { s in
                            HStack(spacing: 8) {
                                Text(s.name)
                                Spacer()
                                Text(when(s)).font(.caption).foregroundStyle(.secondary)
                                let c = CardColours.of(g.colour, dark: false)
                                KeyCaps(keys: s.keys, fill: c.fill, text: c.title)
                                Button("Bring back") { model.bringBack(s.id) }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(CardColours.accent(g.colour))
                            }
                        }
                    } header: {
                        Text(g.name).font(.headline).foregroundStyle(CardColours.accent(g.colour))
                    }
                }
            }
            }
        }
    }

    private func when(_ s: Shortcut) -> String {
        guard let d = s.learnedAt else { return "" }
        if s.recheckDone { return "Learned, no more rechecks" }
        let due = Calendar.current.date(byAdding: .day, value: Rules.recheckAfterDays, to: d) ?? d
        return "Recheck on \(due.formatted(.dateTime.day().month(.abbreviated)))"
    }
}

// MARK: Removed

/// Everything taken off the list. Nothing is ever deleted; it waits here to be brought back.
struct RemovedPage: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let apps = model.removedApps
        let singles = model.removedShortcuts
        if apps.isEmpty && singles.isEmpty {
            VStack(spacing: 6) {
                Text("Nothing removed").font(.headline)
                Text("When you remove a shortcut or a whole app, it moves here instead of being deleted. Bring it back any time.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 380)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("Nothing is ever deleted. Bring back what you want to see again.")
                    .font(.callout).foregroundStyle(CardColours.accent("coral"))
                List {
                    ForEach(apps) { g in
                        Section {
                            ForEach(g.shortcuts) { s in row(s, in: g, button: false) }
                        } header: {
                            HStack {
                                Text(g.name).font(.headline).foregroundStyle(CardColours.accent(g.colour))
                                Text("whole app, \(g.shortcuts.count) shortcuts").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Button("Bring back app") { model.bringBackGroup(g.id) }
                                    .buttonStyle(.borderedProminent).controlSize(.small)
                                    .tint(CardColours.button(g.colour))
                                    .accessibilityIdentifier("bringBackApp-\(g.name)")
                            }
                        }
                    }
                    ForEach(singles) { g in
                        Section {
                            ForEach(g.shortcuts) { s in row(s, in: g, button: true) }
                        } header: {
                            Text(g.name).font(.headline).foregroundStyle(CardColours.accent(g.colour))
                        }
                    }
                }
                .accessibilityIdentifier("removedList")
            }
        }
    }

    private func row(_ s: Shortcut, in g: AppGroup, button: Bool) -> some View {
        HStack(spacing: 8) {
            Text(s.name)
            Spacer()
            let c = CardColours.of(g.colour, dark: false)
            KeyCaps(keys: s.keys, fill: c.fill, text: c.title)
            if button {
                Button("Bring back") { model.bringBackRemoved(s.id) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(CardColours.accent(g.colour))
                    .accessibilityIdentifier("bringBack-\(s.name)")
            }
        }
    }
}

// MARK: Settings

struct LookPage: View {
    @ObservedObject var model: AppModel
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Toggle(isOn: $model.showCards) { (Text(Image(nsImage: Mark.cardsDesktop.menuImage())).baselineOffset(-2) + Text(" Show the cards on the desktop")) }
            LabeledContent {
                Button { AppDelegate.shared.desktop?.setOnTop(true) } label: {
                    Label { Text("Show now") } icon: { Image(nsImage: Mark.cardsFront.menuImage()) }
                        .labelStyle(.titleAndIcon)
                }
                    .buttonStyle(.borderedProminent)
                    .tint(CardColours.button("purple"))
                    .accessibilityIdentifier("showOnTopButton")
            } label: {
                Text("Cards in front of all windows: ⌃ ⌥ K")
                Text("Works in any app, or type \"keys\" in Alfred. Escape, ⌃ ⌥ K again or a click elsewhere sends them back. While they are in front, ⌘ , opens these Settings and ⌘ N adds a shortcut.")
            }
            Toggle(isOn: $model.showPanel) {
                Text("Show Martin's Top Panel")
                Text(model.panel.headings.isEmpty ? "It shows once you add a heading on the Martin's Top Panel page."
                     : "Your own panel at the top of the screen. It comes in front with ⌃ ⌥ K too.")
            }
            .onChange(of: model.showPanel) { _, _ in AppDelegate.shared.topPanel?.refresh() }
            .accessibilityIdentifier("showPanelSwitch")
            Stepper("Shortcuts per card: \(model.rowsPerCard)", value: $model.rowsPerCard, in: 3...12)
            Toggle(isOn: $model.dailyPick) {
                (Text(Image(nsImage: Mark.today.menuImage())).baselineOffset(-2) + Text(" Today's shortcuts"))
                Text("A fresh pick on every card each day, instead of list order.")
            }
            .accessibilityIdentifier("dailyPickSwitch")
            Toggle(isOn: $model.quiz) {
                (Text(Image(nsImage: Mark.quiz.menuImage())).baselineOffset(-2) + Text(" Quiz me"))
                Text("The keys hide until you point at a row or click them. Untick \"Quiz me\" next to an app on the Shortcuts page to always show its keys.")
            }
            .accessibilityIdentifier("quizSwitch")
            Toggle(isOn: $atLogin) {
                Text("Open at login")
                Text("While this is on, the app also comes back by itself if it ever stops unexpectedly.")
            }
                .onChange(of: atLogin) { _, on in
                    if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                    // The keeper follows the switch: its start order is written or removed with it.
                    guard AppModel.testFolder == nil else { return }
                    UserDefaults.standard.set(on, forKey: KeeperJob.wantedKey)
                    if on { KeeperJob.writeFile() } else { KeeperJob.remove() }
                }
                .accessibilityIdentifier("openAtLoginSwitch")
            LabeledContent("Your list is kept in") {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.file]) }
                    .buttonStyle(.borderless)
            }
            LabeledContent {
                Button("Export my list…") { model.exportList() }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("exportList")
            } label: {
                Text("A copy to keep anywhere")
                if !model.lastExport.isEmpty { Text(model.lastExport) }
                if let problem = model.exportProblem { Text(problem).foregroundStyle(.red) }
            }
            LabeledContent {
                HStack(spacing: 12) {
                    if model.undoFile != nil {
                        Button("Undo") { model.offerUndo() }
                            .buttonStyle(.borderless)
                            .help("Puts back the list you had before. It asks first.")
                            .accessibilityIdentifier("undoBringIn")
                    }
                    Button("Bring a list back in…") { model.chooseListToBringIn() }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("bringListIn")
                }
            } label: {
                Text("Bring an exported list back")
                if !model.importNote.isEmpty { Text(model.importNote) }
                if let problem = model.importProblem { Text(problem).foregroundStyle(.red) }
            }
            LabeledContent { Text(Guide.version) } label: { (Text(Image(nsImage: Mark.version.menuImage())).baselineOffset(-2) + Text(" Version")) }
        }
        .formStyle(.grouped)
        .confirmationDialog(model.askingUndo ? "Put your earlier list back?" : "Replace your list with this one?",
                            isPresented: Binding(get: { model.pendingImport != nil },
                                                 set: { if !$0 { model.pendingImport = nil } }),
                            presenting: model.pendingImport) { _ in
            Button(model.askingUndo ? "Put it back" : "Replace my list") { model.bringInPending() }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("confirmReplaceList")
            Button("Cancel", role: .cancel) { model.pendingImport = nil }
        } message: { pending in
            Text(model.question(for: pending))
        }
        .onChange(of: model.showCards) { _, _ in AppDelegate.shared.desktop?.refresh() }
        .onChange(of: model.rowsPerCard) { _, _ in AppDelegate.shared.desktop?.refresh() }
        .onChange(of: model.dailyPick) { _, _ in AppDelegate.shared.desktop?.refresh() }
        .onChange(of: model.quiz) { _, _ in AppDelegate.shared.desktop?.refresh() }
    }
}

// MARK: Guide and news

struct GuidePage: View {
    let sections: [GuideSection]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let course = URL(string: "https://claude.ai/artifact/VF5wVFvBAFKW48NZ6M9GS1") {
                    Link("Course: learn it with a practice screen", destination: course)
                        .font(.body.weight(.semibold)).foregroundStyle(CardColours.accent("pink"))
                        .accessibilityIdentifier("guide-course")
                }
                // 0.9.7: each part is a picture of the real screen and a few short lines.
                ForEach(sections) { s in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(s.title).font(.headline).foregroundStyle(CardColours.accent(s.colour))
                        GuidePartView(section: s, open: s.picture == nil ? nil : { GuideViewer.show(s) })
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("guidePart-\(s.title)")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Signs in this app").font(.headline).foregroundStyle(CardColours.accent("green"))
                    Text("Every mark and colour in this app means one thing only. Here they are.").font(.callout)
                    ForEach(Guide.signs) { group in
                        Text(group.title).font(.callout.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
                        ForEach(group.signs) { sign in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                if let swatch = sign.swatch {
                                    Group {
                                        switch swatch {
                                        case .circle: GuideNumber(n: 1, size: 15)
                                        case .capsule: GuideCapsule(text: "Click")
                                        }
                                    }
                                    .frame(width: 42)
                                }
                                (Text(sign.name).fontWeight(.semibold) + Text(" \u{2014} " + sign.meaning))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .font(.callout)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("signs")
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct NewsPage: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Guide.releases) { r in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Version \(r.version) · \(r.date)").font(.headline)
                            .foregroundStyle(CardColours.accent("purple"))
                        ForEach(r.items, id: \.self) { item in
                            Text("• " + item).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}


// MARK: Top panel (0.8)

/// Design the top panel: headings with his own names and colours, and the shortcuts he picks
/// from any card. Changes wait for Save; Cancel puts the page back as it was.
struct TopPanelPage: View {
    @ObservedObject var model: AppModel
    @State private var draft: [PanelHeading] = []
    @State private var loaded = false

    private var changed: Bool { draft != model.panel.headings }

    var body: some View {
        VStack(spacing: 8) {
            List {
                ForEach($draft) { $h in
                    Section {
                        let lines = PanelRules.lines(h, groups: model.library.groups)
                        if lines.isEmpty {
                            Text("Nothing picked yet. Use Pick shortcut below the heading.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(lines) { line in
                            HStack(spacing: 8) {
                                Text(line.shortcut.name)
                                Text(line.appName).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                let c = CardColours.of(h.colour, dark: false)
                                KeyCaps(keys: line.shortcut.keys, fill: c.fill, text: c.title)
                                Button("Remove") { h.picks.removeAll { $0 == line.shortcut.id } }
                                    .buttonStyle(.bordered).controlSize(.small)
                                    .help("Takes it off the panel only. It stays on its card.")
                            }
                        }
                        PickShortcutButton(groups: model.library.groups, picks: $h.picks)
                            .accessibilityIdentifier("pickShortcut-\(h.name)")
                    } header: {
                        HStack(spacing: 6) {
                            Circle().fill(CardColours.accent(h.colour)).frame(width: 12, height: 12)
                            TextField("Heading", text: $h.name)
                                .textFieldStyle(.plain).font(.headline)
                                .foregroundStyle(CardColours.accent(h.colour))
                                .onSubmit {}   // Return ends the rename; it must not press Save (which closes the window)
                                .accessibilityIdentifier("headingName")
                            Spacer()
                            ColourMenu(colour: h.colour, names: PanelRules.colours) { h.colour = $0 }
                                .accessibilityIdentifier("colourMenu-heading")
                            Button("Remove heading") { draft.removeAll { $0.id == h.id } }
                                .buttonStyle(.bordered).controlSize(.small)
                                .help("Takes the heading off the panel. The shortcuts stay on their cards.")
                        }
                    }
                }
            }
            .accessibilityIdentifier("panelHeadings")
            .overlay {
                if draft.isEmpty {
                    Text("Martin's Top Panel has no headings yet.\nPress Add heading, name it, pick shortcuts, then Save.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Add heading") {
                    draft.append(PanelHeading(name: "Heading \(draft.count + 1)",
                                              colour: PanelRules.nextColour(used: draft.map(\.colour))))
                }
                .accessibilityIdentifier("addHeading")
                Button("Put the panel back at the top") { model.resetPanelPlace() }
                    .help("Centred at the top of the screen, as wide as its headings")
                Spacer()
                Button("Cancel") { draft = model.panel.headings }
                    .keyboardShortcut(.cancelAction)
                    .disabled(!changed)
                Button("Save") {
                    model.savePanelHeadings(draft)
                    draft = model.panel.headings
                    if !draft.isEmpty { model.showPanel = true }
                    AppDelegate.shared.topPanel?.refresh()
                    // 0.9.9: Save is the end of the job, so the window closes (before it stayed open).
                    AppDelegate.shared.manageWindow?.close()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(CardColours.button("amber"))
                .disabled(!changed)
                .accessibilityIdentifier("savePanel")
            }
            Text("Drag the strip at the top of the panel to move it; drag its corner to make it wider.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { if !loaded { draft = model.panel.headings; loaded = true } }
    }
}

/// 0.9.8: Pick shortcut opens a small window with a search box (before: a menu per card, no search).
/// Type part of the name, the card or the keys ("hyper p" finds ⌃ ⌥ ⇧ ⌘ P); a click adds it.
struct PickShortcutButton: View {
    let groups: [AppGroup]
    @Binding var picks: [UUID]
    @State private var open = false
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        Button { text = ""; open = true } label: {
            Label("Pick shortcut", systemImage: "magnifyingglass")
        }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            let found = PanelRules.search(text, groups: groups)
            VStack(alignment: .leading, spacing: 6) {
                TextField("Search name, app or keys — e.g. hyper p", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit {
                        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        if let first = found.first(where: { !picks.contains($0.shortcut.id) }) {
                            picks.append(first.shortcut.id); open = false
                        }
                    }
                    .accessibilityIdentifier("pickSearch")
                if found.isEmpty {
                    Text("Not on any card. Add it on the Shortcuts page first, then pick it here.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Click a line, or press Return for the first one, to add it under this heading.")
                        .font(.caption).foregroundStyle(.secondary)
                    List(found) { line in
                        let taken = picks.contains(line.shortcut.id)
                        Button {
                            picks.append(line.shortcut.id)
                            open = false
                        } label: {
                            HStack(spacing: 6) {
                                Text(line.shortcut.name)
                                Text(line.appName).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Text(taken ? "On this heading" : Rules.displayParts(line.shortcut.keys).joined(separator: " "))
                                    .font(taken ? .caption : .body)
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(taken)
                    }
                    .listStyle(.plain)
                    .accessibilityIdentifier("pickResults")
                }
            }
            .padding(10)
            .frame(width: 440, height: 360, alignment: .top)
            .task { try? await Task.sleep(nanoseconds: 100_000_000); focused = true }
        }
    }
}

/// Pick a colour by name (0.9; before, a click on the dot jumped to the next colour).
struct ColourMenu: View {
    let colour: String
    let names: [String]
    let pick: (String) -> Void

    var body: some View {
        Menu("Colour") {
            ForEach(names, id: \.self) { name in
                Button { pick(name) } label: {
                    if name == colour { Label(name.capitalized, systemImage: "checkmark") } else { Text(name.capitalized) }
                }
            }
        }
        .menuStyle(.button).buttonStyle(.bordered).controlSize(.small)
        .fixedSize()
        .help("Choose the colour by name")
    }
}
