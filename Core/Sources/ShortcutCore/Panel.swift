import Foundation

/// 0.8: one heading on the top panel, named by him, with the shortcuts he picked from any card.
public struct PanelHeading: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var colour: String
    /// Shortcut ids, in his order. A pick never copies the shortcut: it points at the one on its card.
    public var picks: [UUID]

    public init(id: UUID = UUID(), name: String, colour: String, picks: [UUID] = []) {
        self.id = id; self.name = name; self.colour = colour; self.picks = picks
    }

    enum CodingKeys: String, CodingKey { case id, name, colour, picks }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        colour = try c.decodeIfPresent(String.self, forKey: .colour) ?? "amber"
        picks = try c.decodeIfPresent([UUID].self, forKey: .picks) ?? []
    }
}

/// 0.8: the panel at the top of the screen. Its place is kept as offsets from the top-left corner
/// of the screen's free area, so it stays put when the Dock or the screen size changes.
public struct TopPanel: Codable, Equatable {
    public var headings: [PanelHeading]
    public var left: Double?
    public var top: Double?
    public var width: Double?

    public init(headings: [PanelHeading] = [], left: Double? = nil, top: Double? = nil, width: Double? = nil) {
        self.headings = headings; self.left = left; self.top = top; self.width = width
    }

    enum CodingKeys: String, CodingKey { case headings, left, top, width }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        headings = try c.decodeIfPresent([PanelHeading].self, forKey: .headings) ?? []
        left = try c.decodeIfPresent(Double.self, forKey: .left)
        top = try c.decodeIfPresent(Double.self, forKey: .top)
        width = try c.decodeIfPresent(Double.self, forKey: .width)
    }
}

/// One line on the top panel: the shortcut and the card it lives on.
public struct PanelLine: Identifiable, Equatable {
    public var id: UUID { shortcut.id }
    public let shortcut: Shortcut
    public let appName: String
}

/// A rectangle in plain numbers, origin top-left (y grows downwards), so the rules need no AppKit.
public struct PanelBox: Equatable {
    public var x, y, width, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public enum PanelRules {
    /// 0.9.8: search in Pick shortcut. Every word must be found in the shortcut's name, its card's
    /// name or its keys (case and accents ignored). "hyper" stands for ⌃ ⌥ ⇧ ⌘ together; a word of one
    /// letter or sign must be one of the keys (Rules.keyParts), so "hyper p" finds Hyper P and not every "p" in a name.
    /// An empty search keeps every shortcut. Cards and shortcuts on the Removed page are left out.
    public static func search(_ text: String, groups: [AppGroup]) -> [PanelLine] {
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let words = fold(text).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var out: [PanelLine] = []
        for g in groups where g.removedAt == nil {
            for s in g.shortcuts where s.removedAt == nil {
                let keys = fold(s.keys)
                let keyParts = Set(Rules.keyParts(s.keys.replacingOccurrences(of: "+", with: " ")).map(fold))
                let hay = fold(s.name + " " + g.name) + " " + keys
                let hyper = ["⌃", "⌥", "⇧", "⌘"].allSatisfy(keys.contains)
                let ok = words.allSatisfy { w in
                    if w == "hyper" { return hyper }
                    if w.count == 1 { return keyParts.contains(w) }
                    return hay.contains(w)
                }
                if ok { out.append(PanelLine(shortcut: s, appName: g.name)) }
            }
        }
        return out
    }

    public static let minWidth = 320.0
    /// Width of one heading's column when nothing was set yet.
    public static let columnWidth = 240.0
    /// Heading colours: every card colour except teal (his rule: no teal in new things).
    public static let colours = ["amber", "purple", "coral", "blue", "pink", "green"]

    /// The lines under a heading: picks whose shortcut is gone or on the Removed page are skipped,
    /// never deleted, so they come back when the shortcut comes back.
    public static func lines(_ h: PanelHeading, groups: [AppGroup]) -> [PanelLine] {
        h.picks.compactMap { id in
            for g in groups where g.removedAt == nil {
                if let s = g.shortcuts.first(where: { $0.id == id }), s.removedAt == nil {
                    return PanelLine(shortcut: s, appName: g.name)
                }
            }
            return nil
        }
    }

    /// The next heading colour: the first one no heading uses yet.
    public static func nextColour(used: [String]) -> String { Rules.nextColour(in: colours, used: used) }

    /// The colour after this one, for a click on the heading's dot.
    public static func colour(after c: String) -> String {
        let i = colours.firstIndex(of: c) ?? -1
        return colours[(i + 1) % colours.count]
    }

    /// Adds a pick once; a shortcut already under this heading is not added twice.
    public static func pick(_ shortcut: UUID, heading: UUID, in panel: inout TopPanel) {
        guard let h = panel.headings.firstIndex(where: { $0.id == heading }),
              !panel.headings[h].picks.contains(shortcut) else { return }
        panel.headings[h].picks.append(shortcut)
    }

    /// Where the panel goes on a screen whose free area is `area` (top-left origin).
    /// Nothing saved: centred at the top. Saved: kept, but always fully on the screen.
    public static func frame(_ p: TopPanel, columns: Int, height: Double, area: PanelBox) -> PanelBox {
        func finite(_ v: Double?) -> Double? { v.flatMap { $0.isFinite ? $0 : nil } }
        let aw = max(0, finite(area.width) ?? 0), ah = max(0, finite(area.height) ?? 0)
        let natural = max(minWidth, Double(max(1, columns)) * columnWidth + 16)
        let w = min(max(minWidth, finite(p.width) ?? natural), aw)
        let h = min(max(0, finite(height) ?? 0), ah)
        let x = finite(p.left) ?? (aw - w) / 2
        let y = finite(p.top) ?? 6
        return PanelBox(x: (finite(area.x) ?? 0) + min(max(0, x), aw - w),
                        y: (finite(area.y) ?? 0) + min(max(0, y), ah - h),
                        width: w, height: h)
    }
}
