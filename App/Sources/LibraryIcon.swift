import SwiftUI
import AppKit

/// AMS Icon Library "keycap" drawing (a keyboard key), on a 24x24 grid scaled to the rect.
/// Stroke it with lineWidth ~1.9 * (size / 24), round caps and joins.
struct KeysIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let ox = rect.midX - 12 * s
        let oy = rect.midY - 12 * s
        var path = Path()
        path.addRoundedRect(in: CGRect(x: ox + 3.5 * s, y: oy + 4.5 * s, width: 17 * s, height: 15 * s),
                            cornerSize: CGSize(width: 3.5 * s, height: 3.5 * s))
        path.addRoundedRect(in: CGRect(x: ox + 7 * s, y: oy + 8 * s, width: 10 * s, height: 6.5 * s),
                            cornerSize: CGSize(width: 2 * s, height: 2 * s))
        return path
    }
}

/// 18x18 pt template image of the keycap drawing for the menu bar.
func keysMenuBarImage() -> NSImage {
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: true) { rect in
        let s = rect.width / 24
        let path = NSBezierPath(roundedRect: NSRect(x: 3.5 * s, y: 4.5 * s, width: 17 * s, height: 15 * s),
                                xRadius: 3.5 * s, yRadius: 3.5 * s)
        path.append(NSBezierPath(roundedRect: NSRect(x: 7 * s, y: 8 * s, width: 10 * s, height: 6.5 * s),
                                 xRadius: 2 * s, yRadius: 2 * s))
        path.lineWidth = 1.5
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        NSColor.black.setStroke()
        path.stroke()
        return true
    }
    image.isTemplate = true
    return image
}

/// The AMS-Icons drawings this app shows in its menu bar menu and on the Settings page, copied
/// from AMS-Icons (AppMarks.swift / HandIconCatalog.swift) on the 24-point grid. One mark, one meaning.
enum Mark: String {
    case cardsFront, cardsDesktop, add, settings, today, quiz, learned, version, quit, warning, pen

    var path: String {
        switch self {
        // AppMark.shortcutCardsFront: the cards in front of all windows.
        case .cardsFront: return "M6.5 14.5h-1a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v1 M10.5 8.5h8a2 2 0 0 1 2 2v7a2 2 0 0 1-2 2h-8a2 2 0 0 1-2-2v-7a2 2 0 0 1 2-2Z M13 12h3a1.5 1.5 0 0 1 1.5 1.5v1a1.5 1.5 0 0 1-1.5 1.5h-3a1.5 1.5 0 0 1-1.5-1.5v-1a1.5 1.5 0 0 1 1.5-1.5Z"
        // AppMark.shortcutCardsDesktop: the cards on the desktop.
        case .cardsDesktop: return "M5.5 4h13a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z M9 20.5h6 M12 17v3.5 M8 10.5h8a1 1 0 0 1 1 1v1a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1v-1a1 1 0 0 1 1-1Z"
        // AppMark.shortcutAdd: add a shortcut.
        case .add: return "M7 4.5h10a3.5 3.5 0 0 1 3.5 3.5v8a3.5 3.5 0 0 1-3.5 3.5H7A3.5 3.5 0 0 1 3.5 16V8A3.5 3.5 0 0 1 7 4.5Z M12 8.5v7 M8.5 12h7"
        // AppMark.shortcutSettings: the list and its settings.
        case .settings: return "M4 8h9 M17 8h3 M15 5.5v5 M4 16h3 M11 16h9 M9 13.5v5"
        // AppMark.today (a sun): today's pick.
        case .today: return "M8 12a4 4 0 1 0 8 0a4 4 0 1 0 -8 0 M12 2.8v2.4 M12 18.8v2.4 M2.8 12h2.4 M18.8 12h2.4 M5.5 5.5l1.7 1.7 M16.8 16.8l1.7 1.7 M5.5 18.5l1.7-1.7 M16.8 7.2l1.7-1.7"
        // AppMark.question: Quiz me.
        case .quiz: return "M4 12a8 8 0 1 0 16 0a8 8 0 1 0 -16 0 M9.6 9.6A2.4 2.4 0 1 1 12 12v1.8 M12 16.8h.01"
        // Hand icon "trophy": what you learned.
        case .learned: return "M7.5 3.5h9v5a4.5 4.5 0 0 1-9 0Z M7.5 5H4.5v1.5a3 3 0 0 0 3.3 3 M16.5 5h3v1.5a3 3 0 0 1-3.3 3 M12 13v3.5 M9.5 16.5h5l1 4h-7Z"
        // AppMark.info: the version.
        case .version: return "M4 12a8 8 0 1 0 16 0a8 8 0 1 0 -16 0 M12 11v5.5 M12 8h.01"
        // AppMark.powerOff: quit.
        case .quit: return "M12 3v8.5 M7.5 6.2a7.5 7.5 0 1 0 9 0"
        // AppMark.warning: the list could not be saved.
        case .warning: return "M12 4 3.5 19.5h17Z M12 10v4.5 M12 17h.01"
        // HandIcon "edit": the pen on Martin's Top Panel that opens its Design page.
        case .pen: return "M5 15.5l.8-3.4 7.4-7.4a1.8 1.8 0 0 1 2.6 2.6l-7.4 7.4Z M11.6 6.3l2.6 2.6 M4 20.5h16"
        }
    }

    /// A 16 pt template image for a menu line (stroke 1.3 pt, round ends and joins).
    /// `tint` makes it a coloured (non-template) image, e.g. red for the warning line.
    func menuImage(tint: NSColor? = nil) -> NSImage {
        let d = path
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { rect in
            let k = rect.width / 24
            let cg = SVGPath.path(d).cgPath
            var t = CGAffineTransform(scaleX: k, y: k)
            guard let scaled = cg.copy(using: &t) else { return false }
            let ctx = NSGraphicsContext.current!.cgContext
            ctx.addPath(scaled)
            ctx.setLineWidth(1.3)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.setStrokeColor((tint ?? .black).cgColor)
            ctx.strokePath()
            return true
        }
        image.isTemplate = tint == nil
        return image
    }
}

/// A mark drawn in SwiftUI at any size, in the colour around it.
struct MarkView: View {
    let mark: Mark
    var size: CGFloat = 14
    var body: some View {
        GridShape(d: mark.path)
            .stroke(style: StrokeStyle(lineWidth: 1.9 * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A Mark drawn in SwiftUI on the 24-point grid, scaled to its frame.
struct MarkShape: Shape {
    let mark: Mark
    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 24
        return SVGPath.path(mark.path).applying(CGAffineTransform(scaleX: k, y: k).translatedBy(x: rect.minX / k, y: rect.minY / k))
    }
}
