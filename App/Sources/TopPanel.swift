import SwiftUI
import AppKit
import Combine
import ShortcutCore

/// 0.8: the panel at the top of the screen that he designs himself. It lives on the desktop like
/// the cards and comes in front with them (⌃ ⌥ K). Drag the strip to move it, the corner to resize.
@MainActor
final class TopPanelController {
    let panel = DesktopPanel()
    let state = TopPanelState()
    private let host: NSHostingView<TopPanelView>
    private var bag = Set<AnyCancellable>()
    private(set) var onTop = false

    init(model: AppModel) {
        host = NSHostingView(rootView: TopPanelView(model: model, state: state))
        host.setAccessibilityIdentifier("topPanel")
        panel.contentView = host
        panel.onEscape = { AppDelegate.shared.desktop?.setOnTop(false) }
        state.controller = self
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }
            .store(in: &bag)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
        refresh()
    }

    private var area: NSRect { NSScreen.screens.first?.visibleFrame ?? .zero }

    /// Puts the panel where it was saved (or centred at the top), fully on the screen.
    func refresh() {
        guard !state.dragging else { return }
        let model = AppModel.shared
        panel.appearance = model.look == "day" ? NSAppearance(named: .aqua)
            : model.look == "night" ? NSAppearance(named: .darkAqua) : nil
        let p = model.panel
        guard (model.showPanel || onTop), !p.headings.isEmpty, area.width > 0 else {
            panel.orderOut(nil); return
        }
        let a = area
        let natural = PanelRules.frame(p, columns: p.headings.count, height: 1,
                                       area: PanelBox(x: 0, y: 0, width: Double(a.width), height: Double(a.height)))
        state.width = natural.width
        host.layout()
        let height = Double(host.fittingSize.height)
        let box = PanelRules.frame(p, columns: p.headings.count, height: height,
                                   area: PanelBox(x: 0, y: 0, width: Double(a.width), height: Double(a.height)))
        state.width = box.width
        let frame = NSRect(x: a.minX + box.x, y: a.maxY - box.y - box.height, width: box.width, height: box.height)
        panel.setFrame(frame, display: true)
        if onTop { panel.makeKeyAndOrderFront(nil) } else { panel.orderFrontRegardless() }
    }

    /// Comes in front with the cards, and goes back with them.
    func setOnTop(_ on: Bool) {
        onTop = on
        panel.onTop = on
        panel.level = on ? .popUpMenu
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.hasShadow = on
        if !on, panel.isKeyWindow { panel.resignKey() }
        refresh()
    }

    // MARK: Moving and resizing by hand

    private var startMouse: NSPoint = .zero
    private var startFrame: NSRect = .zero

    func beginDrag() {
        state.dragging = true
        startMouse = NSEvent.mouseLocation
        startFrame = panel.frame
    }

    /// The strip: the whole panel follows the pointer.
    func moveDrag() {
        let m = NSEvent.mouseLocation
        panel.setFrameOrigin(NSPoint(x: startFrame.minX + m.x - startMouse.x, y: startFrame.minY + m.y - startMouse.y))
    }

    /// The corner: wider or narrower; the left edge and the top stay where they are.
    func resizeDrag() {
        let m = NSEvent.mouseLocation
        let w = min(max(PanelRules.minWidth, startFrame.width + m.x - startMouse.x), area.width)
        state.width = w
        host.layout()
        let h = host.fittingSize.height
        panel.setFrame(NSRect(x: startFrame.minX, y: startFrame.maxY - h, width: w, height: h), display: true)
    }

    /// Lets go: the new place is saved (offsets from the screen's top-left corner).
    func endDrag() {
        state.dragging = false
        let f = panel.frame, a = area
        AppModel.shared.setPanelPlace(left: Double(f.minX - a.minX), top: Double(a.maxY - f.maxY), width: Double(f.width))
    }

    /// The panel's own view (for picture mode).
    var contentHost: NSView { host }

    func snapshot(to url: URL) {
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

@MainActor
final class TopPanelState: ObservableObject {
    @Published var width: Double = 960
    var dragging = false
    weak var controller: TopPanelController?
}

struct TopPanelView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: TopPanelState
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let frame = CardColours.of("amber", dark: scheme == .dark)
        let headings = model.panel.headings
        VStack(spacing: 4) {
            strip(frame)
            HStack(alignment: .top, spacing: 6) {
                ForEach(headings) { h in column(h) }
            }
            corner(frame)
        }
        .padding(.horizontal, 8).padding(.top, 2).padding(.bottom, 2)
        .frame(width: state.width, alignment: .top)
        .background(frame.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(frame.mark.opacity(0.6), lineWidth: 1))
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The strip at the top: drag it to move the panel; the pen opens the Top panel page.
    private func strip(_ c: CardColours) -> some View {
        HStack(spacing: 6) {
            Text("≡").font(.headline).foregroundStyle(c.mark)
            Text("Drag here to move · click a shortcut to change it").font(.caption2).foregroundStyle(c.mark)
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            PenButton(c: c)
        }
        .frame(height: 18)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { _ in
                if !state.dragging { state.controller?.beginDrag() }
                state.controller?.moveDrag()
            }
            .onEnded { _ in state.controller?.endDrag() })
        .help("Drag to move the panel anywhere on the screen")
        .accessibilityIdentifier("topPanelStrip")
    }

    /// The corner at the bottom right: drag to make the panel wider or narrower.
    private func corner(_ c: CardColours) -> some View {
        HStack {
            Spacer()
            ResizeMark().stroke(c.mark, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
                .frame(width: 10, height: 10).padding(3)
                // 0.9.2: a plain AppKit grip, 26 pt wide, so the drag always takes (the SwiftUI drag
                // on the tiny mark did not start for him).
                .overlay(ResizeGrip(controller: state.controller).frame(width: 26, height: 22))
                .help("Drag the corner to make the panel wider or narrower")
                .accessibilityIdentifier("topPanelCorner")
        }
        .frame(height: 12)
    }

    private func column(_ h: PanelHeading) -> some View {
        let c = CardColours.of(h.colour, dark: scheme == .dark)
        let lines = model.panelLines(h)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                CardAppIcon(name: h.name)
                Text(h.name).font(.headline).foregroundStyle(c.title).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if lines.isEmpty {
                Text("Nothing picked yet. Click the pen to pick shortcuts.").font(.caption).foregroundStyle(c.mark)
            }
            ForEach(lines) { line in
                HStack(spacing: 6) {
                    Text(line.shortcut.name).font(.callout).foregroundStyle(c.text).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    KeyCaps(keys: line.shortcut.keys, fill: c.key, text: c.keyText)
                }
                .contentShape(Rectangle())
                // 0.8.2: a click opens the shortcut to change it (the same window as "Change…" on its card).
                .onTapGesture {
                    AppDelegate.shared.desktop?.setOnTop(false)
                    AppDelegate.shared.openEditor(shortcut: line.shortcut, appName: line.appName)
                }
                .help("Click to change \(line.shortcut.name) — from the \(line.appName) card")
                .accessibilityIdentifier("panelLine-\(line.shortcut.name)")
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(c.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityIdentifier("panelHeading-\(h.name)")
    }
}

/// Two short slanted lines in a corner: "drag here to resize".
struct ResizeMark: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.move(to: CGPoint(x: r.maxX, y: r.midY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        return p
    }
}

/// 0.9.2: the pen that opens the Design page. No box around it; a soft highlight only while
/// the pointer is over it (his ask: the yellow box only when passing over).
struct PenButton: View {
    let c: CardColours
    @State private var over = false

    var body: some View {
        Button { AppDelegate.shared.openPage("toppanel") } label: {
            MarkShape(mark: .pen).stroke(c.mark, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                .frame(width: 13, height: 13)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(c.mark.opacity(over ? 0.18 : 0)))
                .overlay(Capsule().stroke(c.mark.opacity(0.6), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { over = $0 }
        .help("Design the panel: name the headings, change their colours and pick shortcuts")
        .accessibilityLabel("Design the panel")
        .accessibilityIdentifier("topPanelDesign")
    }
}

/// 0.9.2: the resize corner as a plain AppKit view: it takes the mouse itself, shows the
/// left-right resize pointer, and drives the controller's resize.
struct ResizeGrip: NSViewRepresentable {
    weak var controller: TopPanelController?
    func makeNSView(context: Context) -> GripView { let v = GripView(); v.controller = controller; return v }
    func updateNSView(_ v: GripView, context: Context) { v.controller = controller }

    final class GripView: NSView {
        weak var controller: TopPanelController?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        override func mouseDown(with e: NSEvent) { MainActor.assumeIsolated { controller?.beginDrag() } }
        override func mouseDragged(with e: NSEvent) { MainActor.assumeIsolated { controller?.resizeDrag() } }
        override func mouseUp(with e: NSEvent) { MainActor.assumeIsolated { controller?.endDrag() } }
    }
}
