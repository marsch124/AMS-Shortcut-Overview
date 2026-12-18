import AppKit
import SwiftUI
import ShortcutCore

/// 0.10: the small icon of the installed app a card or panel heading is named after.
@MainActor
enum AppIcons {
    private static var cache: [String: NSImage?] = [:]
    private static var apps: [String: URL]?

    /// 0.10: reads the app folders in the background at launch, then redraws.
    static func preload(done: @escaping @MainActor () -> Void) {
        Task.detached(priority: .utility) {
            let found = scan()
            await MainActor.run { apps = found; cache = [:]; AppIconsReady.shared.ready = true; done() }
        }
    }

    /// Installed apps by name (without ".app"); empty until the background read is done.
    private static func installed() -> [String: URL] { apps ?? [:] }

    nonisolated private static func scan() -> [String: URL] {
        var found: [String: URL] = [:]
        let fm = FileManager.default
        let dirs = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications",
                    "/System/Applications/Utilities", "/Applications/Utilities"]
        for d in dirs {
            for f in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where f.hasSuffix(".app") {
                let name = String(f.dropLast(4))
                if found[name] == nil { found[name] = URL(fileURLWithPath: d).appendingPathComponent(f) }
            }
        }
        found["Finder"] = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        return found
    }

    static func icon(for card: String) -> NSImage? {
        if let hit = cache[card] { return hit }
        let all = installed()
        guard apps != nil else { return nil }
        var img: NSImage?
        if let name = AppMatch.match(card: card, appNames: Array(all.keys)), let url = all[name] {
            img = NSWorkspace.shared.icon(forFile: url.path)
        }
        cache[card] = img
        return img
    }
}

/// Tells the icon views when the background read is done, so they draw again.
@MainActor
final class AppIconsReady: ObservableObject {
    static let shared = AppIconsReady()
    @Published var ready = false
}

/// The icon, 16 pt; nothing at all when no app matches.
struct CardAppIcon: View {
    let name: String
    @ObservedObject private var ready = AppIconsReady.shared
    var body: some View {
        if ready.ready, let img = AppIcons.icon(for: name) {
            Image(nsImage: img).resizable().interpolation(.high)
                .frame(width: 16, height: 16)
                .accessibilityIdentifier("cardIcon-\(name)")
        }
    }
}
