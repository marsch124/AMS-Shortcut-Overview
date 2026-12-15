import SwiftUI
import AppKit

/// 0.9.7: picture mode. A copy started on a TEST list (AMS_SHORTCUTS_FOLDER) with `--snapshots <folder>` draws the
/// screens that How it works shows, by day and by night, and quits. The windows are never shown on the screen.
/// Tools/guide-pictures.py starts it with an invented list and cuts the parts out.
@MainActor
enum PictureMode {
    static func run(folder: URL, scale: CGFloat, prefix: String, onlyCards: Bool) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let app = AppDelegate.shared!
        app.desktop?.panel.alphaValue = 0
        app.topPanel?.panel.alphaValue = 0
        for tag in ["day", "night"] {
            let look = NSAppearance(named: tag == "day" ? .aqua : .darkAqua)
            NSApp.appearance = look
            app.desktop?.refresh(); app.topPanel?.refresh()
            app.desktop?.panel.appearance = look; app.topPanel?.panel.appearance = look
            await pause(0.6)
            if let v = app.desktop?.contentHost { render(v, scale, folder, "\(prefix)cards-\(tag)") }
            if onlyCards { continue }
            if let v = app.topPanel?.contentHost { render(v, scale, folder, "toppanel-\(tag)") }
            for page in ["shortcuts", "toppanel", "learned", "removed", "settings", "guide"] {
                app.openPage(page)
                app.manageWindow?.appearance = look
                await pause(0.8)
                if let v = app.manageWindow?.contentView { render(v, scale, folder, "page-\(page)-\(tag)") }
            }
            // the bigger view of one guide part, drawn for a look (not used in the guide)
            if let section = Guide.howItWorks.first(where: { $0.picture == "cards" }) {
                let host = NSHostingView(rootView: GuideViewerView(section: section, zoom: 1.5))
                let w = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false; w.contentView = host; w.appearance = look; w.alphaValue = 0; w.orderFront(nil)
                await pause(0.5)
                render(host, scale, folder, "viewer-\(tag)")
                w.close()
            }
            if let group = app.model.groups.first(where: { $0.name == "Finder" }), let s = group.shortcuts.first {
                app.openEditor(shortcut: s, appName: group.name)
                app.editorWindow?.appearance = look
                await pause(0.8)
                if let v = app.editorWindow?.contentView { render(v, scale, folder, "editor-\(tag)") }
                app.editorWindow?.close()
            }
        }
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    /// One view as a PNG, `scale` pixels to a point.
    private static func render(_ view: NSView, _ scale: CGFloat, _ folder: URL, _ name: String) {
        view.layoutSubtreeIfNeeded()
        let b = view.bounds
        guard b.width > 0, b.height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * scale), pixelsHigh: Int(b.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = b.size
        view.cacheDisplay(in: b, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        print("\(name).png \(Int(b.width)) x \(Int(b.height)) points")
    }
}
