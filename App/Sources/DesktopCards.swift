import SwiftUI
import AppKit
import Combine
import ShortcutCore

/// The borderless window that sits on the desktop, behind all other windows.
final class DesktopPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }
    /// In front of all windows the panel takes the keys, so Escape sends the cards back.
    var onTop = false
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { onTop }
    override var canBecomeMain: Bool { false }
    override func keyDown(with event: NSEvent) {
        if onTop, event.keyCode == 53 { onEscape?() } else { super.keyDown(with: event) }
    }
    override func cancelOperation(_ sender: Any?) { if onTop { onEscape?() } }
    /// While in front: ⌘ , opens Settings (0.8.1), ⌘ N a new shortcut (0.8.2).
    /// The cards go back first, so the window is not hidden behind them.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onTop, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case ",":
                onEscape?()
                DispatchQueue.main.async { AppDelegate.shared.openPage("settings") }
                return true
            case "n":
                onEscape?()
                DispatchQueue.main.async { AppDelegate.shared.openEditor(shortcut: nil, appName: "") }
                return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// 0.10: a full-screen layer, 45 % black by day and night, just below the cards in front.
final class DimPanel: NSPanel {
    var onClick: (() -> Void)?
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        backgroundColor = NSColor.black.withAlphaComponent(0.45)
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        setFrame(frame, display: false)
        setAccessibilityIdentifier("dimLayer")
        let v = DimView(frame: NSRect(origin: .zero, size: frame.size))
        v.owner = self
        contentView = v
    }
    override var canBecomeKey: Bool { false }
    /// A layer on its way out takes no clicks.
    func retire() { onClick = nil; ignoresMouseEvents = true }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func rightMouseDown(with event: NSEvent) { onClick?() }
}

/// Takes the very first click, even while another app is active.
final class DimView: NSView {
    weak var owner: DimPanel?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { owner?.onClick?() }
    override func rightMouseDown(with event: NSEvent) { owner?.onClick?() }
}

@MainActor
final class DesktopController {
    let panel = DesktopPanel()
    private let host: NSHostingView<CardStrip>
    private var bag = Set<AnyCancellable>()
    private var clickAway: Any?
    /// 0.10: the dark see-through layers behind the cards while they are in front, one per screen.
    private var dims: [DimPanel] = []
    /// The cards are in front of all windows (⌃ ⌥ K, the menu or the Alfred keyword).
    private(set) var onTop = false

    init(model: AppModel) {
        host = NSHostingView(rootView: CardStrip(model: model))
        host.setAccessibilityIdentifier("desktopCards")
        panel.contentView = host
        panel.onEscape = { [weak self] in self?.setOnTop(false) }
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.onTop { self.showDim(true, rebuild: true) }
                self.refresh()
            }
            .store(in: &bag)
        refresh()
    }

    func refresh() {
        let model = AppModel.shared
        panel.appearance = model.look == "day" ? NSAppearance(named: .aqua)
            : model.look == "night" ? NSAppearance(named: .darkAqua) : nil
        // 0.10: the dim layer follows the cards: none without visible cards, back when they return.
        if onTop { showDim(!model.visibleGroups.isEmpty) }
        guard model.showCards || onTop, !model.visibleGroups.isEmpty, let screen = NSScreen.screens.first else {
            panel.orderOut(nil); return
        }
        let area = screen.visibleFrame
        // Cards that do not fit side by side go to a second row above.
        let perRow = Rules.cardsPerRow(width: Double(area.width) - 28)
        if model.cardsPerRow != perRow { model.cardsPerRow = perRow }
        host.layout()
        let size = host.fittingSize
        let width = min(size.width, area.width - 24)
        let frame = NSRect(x: area.midX - width / 2, y: area.minY + 14, width: width, height: size.height)
        panel.setFrame(frame, display: true)
        if onTop {
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    func toggleOnTop() { setOnTop(!onTop) }

    /// Brings the cards in front of all windows, or sends them back to the desktop.
    func setOnTop(_ on: Bool) {
        onTop = on
        panel.onTop = on
        panel.level = on ? .popUpMenu
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.hasShadow = on
        if let clickAway { NSEvent.removeMonitor(clickAway); self.clickAway = nil }
        if on {
            // A click anywhere outside the cards sends them back.
            clickAway = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                DispatchQueue.main.async { self?.setOnTop(false) }
            }
        } else if panel.isKeyWindow {
            panel.resignKey()
        }
        showDim(on)
        // 0.8: the top panel comes in front and goes back with the cards.
        AppDelegate.shared?.topPanel?.setOnTop(on)
        refresh()
    }

    /// 0.10: fades the dim layer in on every screen, just below the cards and the panel; fades it out
    /// and removes it when the cards go back. A click on it sends the cards back.
    private func showDim(_ on: Bool, rebuild: Bool = false) {
        // Repeated presses keep the layers already shown.
        if on, !rebuild, !dims.isEmpty { return }
        let old = dims
        dims = []
        for d in old {
            d.retire()
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.15
                d.animator().alphaValue = 0
            }, completionHandler: { d.orderOut(nil) })
        }
        guard on, !AppModel.shared.visibleGroups.isEmpty else { return }
        for screen in NSScreen.screens {
            let d = DimPanel(frame: screen.frame)
            d.onClick = { [weak self] in self?.setOnTop(false) }
            d.alphaValue = 0
            d.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                d.animator().alphaValue = 1
            }
            dims.append(d)
        }
    }

    /// The cards' own view (for picture mode).
    var contentHost: NSView { host }

    /// Writes a picture of the cards for checks.
    func snapshot(to url: URL) {
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

// MARK: - The cards

struct CardStrip: View {
    @ObservedObject var model: AppModel
    @StateObject private var drag = CardDrag()

    var body: some View {
        // Bottom row first: the first cards keep their place, later ones sit in a row above.
        let rows = Rules.cardRows(model.visibleGroups, perRow: model.cardsPerRow)
        VStack(spacing: 10) {
            ForEach(Array(rows.enumerated().reversed()), id: \.offset) { _, row in
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(row) { group in
                        AppCard(model: model, group: group, drag: drag)
                    }
                }
                // The row with the card being dragged is drawn on top, so the card stays visible.
                .zIndex(row.contains { $0.id == drag.moving } ? 1 : 0)
            }
        }
        .coordinateSpace(name: CardDrag.space)
        .onPreferenceChange(CardFrames.self) { drag.frames = $0 }
        .padding(2)
        .fixedSize()
    }
}

/// Dragging a card by its heading onto another card on the desktop. Built on a plain drag
/// gesture (not the Mac's drag and drop), because the cards' app is never the active app.
@MainActor
final class CardDrag: ObservableObject {
    static let space = "cardStrip"
    @Published var moving: UUID?
    @Published var offset: CGSize = .zero
    @Published var target: UUID?
    var frames: [UUID: CGRect] = [:]

    func changed(_ id: UUID, _ v: DragGesture.Value) {
        moving = id
        offset = v.translation
        target = frames.first { $0.key != id && $0.value.contains(v.location) }?.key
    }

    func ended(_ id: UUID, _ v: DragGesture.Value, model: AppModel) {
        let onto = frames.first { $0.key != id && $0.value.contains(v.location) }?.key
        moving = nil; offset = .zero; target = nil
        if let onto { model.moveGroup(id, onto: onto) }
    }
}

struct CardFrames: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

struct AppCard: View {
    @ObservedObject var model: AppModel
    let group: AppGroup
    @ObservedObject var drag: CardDrag
    @Environment(\.colorScheme) private var scheme
    @State private var ticking: Set<UUID> = []
    @State private var pointing: UUID?
    @State private var revealed: Set<UUID> = []

    var body: some View {
        let c = CardColours.of(group.colour, dark: scheme == .dark)
        let shown = model.cardRows(group)
        let rows = Array(shown.prefix(max(1, model.rowsPerCard)))
        let learned = Rules.learnedCount(group, now: model.now)
        let moving = drag.moving == group.id

        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                // Only the heading (≡ and the name) starts a drag; ticks, keys and + stay clicks.
                HStack(spacing: 5) {
                    Text("≡").font(.headline).foregroundStyle(c.title.opacity(0.55))
                        .accessibilityIdentifier("cardGrip-\(group.name)")
                    CardAppIcon(name: group.name)
                    Text(group.name).font(.headline).foregroundStyle(c.title)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named(CardDrag.space))
                    .onChanged { drag.changed(group.id, $0) }
                    .onEnded { drag.ended(group.id, $0, model: model) })
                .help("Drag by the heading onto another card to put \(group.name) there")
                .accessibilityIdentifier("cardHeading-\(group.name)")
                if model.dailyPick {
                    Text("Today").font(.caption2.weight(.medium)).foregroundStyle(c.mark)
                        .accessibilityIdentifier("todayLabel-\(group.name)")
                }
                Spacer(minLength: 8)
                if learned > 0 {
                    Text("\(learned) learned").font(.caption2).foregroundStyle(c.mark)
                }
                Button { AppDelegate.shared.openEditor(shortcut: nil, appName: group.name) } label: {
                    PlusMark().stroke(c.mark, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                        .frame(width: 10, height: 10).padding(3).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Add a shortcut for \(group.name)")
                .accessibilityIdentifier("cardAdd-\(group.name)")
            }
            .padding(.bottom, 2)

            ForEach(rows) { s in
                row(s, colours: c)
            }
            if shown.count > rows.count {
                Text("\(shown.count - rows.count) more").font(.caption2).foregroundStyle(c.mark)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(width: 260, alignment: .leading)
        .background(c.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(CardColours.accent(group.colour), lineWidth: drag.target == group.id ? 3 : 0))
        .background(GeometryReader { geo in
            Color.clear.preference(key: CardFrames.self, value: [group.id: geo.frame(in: .named(CardDrag.space))])
        })
        .opacity(moving ? 0.85 : 1)
        .shadow(color: .black.opacity(moving ? 0.25 : 0), radius: 6, y: 2)
        .offset(moving ? drag.offset : .zero)
        .zIndex(moving ? 1 : 0)
        .accessibilityIdentifier("card-\(group.name)")
    }

    @ViewBuilder private func row(_ s: Shortcut, colours c: CardColours) -> some View {
        let recheck = model.status(s) == .recheck
        let done = ticking.contains(s.id)
        HStack(spacing: 6) {
            Button { tick(s) } label: {
                TickCircle(done: done, colour: c.mark).frame(width: 14, height: 14).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(recheck ? "Still know it? Tick to stop the rechecks. It stays in your list." : "Tick when you know it")
            .accessibilityIdentifier("tick-\(s.name)")

            Text(s.name).font(.callout).foregroundStyle(c.text).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .strikethrough(done, color: c.mark)
            if recheck {
                Text("Still know it?").font(.caption2.weight(.medium)).foregroundStyle(c.fill)
                    .padding(.horizontal, 4).background(c.mark, in: Capsule())
            }
            Spacer(minLength: 6)
            let hidden = Rules.quizzes(group, quizOn: model.quiz) && pointing != s.id && !revealed.contains(s.id)
            KeyCaps(keys: s.keys, fill: c.key, text: c.keyText, hidden: hidden)
                .contentShape(Rectangle())
                .onTapGesture {
                    if revealed.contains(s.id) { revealed.remove(s.id) } else { revealed.insert(s.id) }
                }
                .help(Rules.quizzes(group, quizOn: model.quiz) ? "Point here or click to see the keys" : "")
                .accessibilityIdentifier("keys-\(s.name)")
        }
        .contentShape(Rectangle())
        .background(HoverArea { inside in
            if inside { pointing = s.id } else if pointing == s.id { pointing = nil }
        })
        .contextMenu {
            Button("Change…") { AppDelegate.shared.openEditor(shortcut: s, appName: group.name) }
            if recheck { Button("Still learning") { model.bringBack(s.id) } }
            Button("I know it") { tick(s) }
            if model.quiz {
                Divider()
                Button(group.noQuiz ? "Quiz me on this card" : "Show the keys on this card") {
                    model.setQuiz(group.noQuiz, group: group.id)
                }
            }
        }
    }

    private func tick(_ s: Shortcut) {
        withAnimation(.easeOut(duration: 0.2)) { _ = ticking.insert(s.id) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            ticking.remove(s.id)
            model.tick(s.id)
        }
    }
}

struct KeyCaps: View {
    let keys: String
    let fill: Color
    let text: Color
    /// Quiz: each key shows "?" so you see how many keys it takes, not which.
    var hidden = false
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(Rules.displayParts(keys).enumerated()), id: \.offset) { _, part in
                Text(hidden ? "?" : part)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(text)
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .frame(minWidth: 18)
                    .background(fill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .fixedSize()
    }
}

/// Empty circle; when ticked a hand-drawn check appears inside.
struct TickCircle: View {
    let done: Bool
    let colour: Color
    var body: some View {
        ZStack {
            Circle().stroke(colour, lineWidth: 1.5)
            if done {
                CheckMark().stroke(colour, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .padding(3.5)
            }
        }
    }
}

struct CheckMark: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.38, y: r.maxY - r.height * 0.1))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.1))
        return p
    }
}

struct PlusMark: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.move(to: CGPoint(x: r.minX, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        return p
    }
}

/// Notices the mouse pointer even though the cards' app is never the active app
/// (SwiftUI's own hover only works in the active app).
struct HoverArea: NSViewRepresentable {
    let changed: (Bool) -> Void
    func makeNSView(context: Context) -> TrackingView { TrackingView(changed: changed) }
    func updateNSView(_ v: TrackingView, context: Context) { v.changed = changed }

    final class TrackingView: NSView {
        var changed: (Bool) -> Void
        init(changed: @escaping (Bool) -> Void) { self.changed = changed; super.init(frame: .zero) }
        required init?(coder: NSCoder) { fatalError() }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }
        override func mouseEntered(with event: NSEvent) { changed(true) }
        override func mouseExited(with event: NSEvent) { changed(false) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
