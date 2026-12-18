import Foundation

/// 0.10: which installed app a card's name belongs to, for the small app icon on the card.
public enum AppMatch {
    /// The short name used for matching: "AMS Hand Over" → "hand over", "Autodesk Fusion" → "fusion".
    public static func short(_ appName: String) -> String {
        var n = appName.lowercased()
        if n.hasSuffix(".app") { n.removeLast(4) }
        for p in ["ams ", "autodesk "] where n.hasPrefix(p) { n.removeFirst(p.count) }
        return n.trimmingCharacters(in: .whitespaces)
    }

    /// The app (one of `appNames`) a card name means, or nil: same name, or the card name starts
    /// with the app's name and a space ("Hand Over capture" → AMS Hand Over). The longest name wins;
    /// a tie goes to the full name first in alphabetical order, so the result is always the same.
    /// An app name that only starts with the card name never matches ("System" ≠ System Settings).
    public static func match(card: String, appNames: [String]) -> String? {
        let c = card.lowercased().trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty else { return nil }
        return appNames.map { ($0, short($0)) }
            .filter { !$0.1.isEmpty && (c == $0.1 || c.hasPrefix($0.1 + " ")) }
            .sorted { $0.1.count != $1.1.count ? $0.1.count > $1.1.count : $0.0 < $1.0 }
            .first?.0
    }
}
