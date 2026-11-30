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

/// 16x16 pt template image of the AMS-Icons app mark "shortcutCardsFront" (a card with a key,
/// in front of another card) for the menu line "Show cards in front of all windows".
func cardsFrontMenuImage() -> NSImage {
    let size = NSSize(width: 16, height: 16)
    let image = NSImage(size: size, flipped: true) { rect in
        let s = rect.width / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * s, y: y * s) }
        let k: CGFloat = 0.552
        let back = NSBezierPath()
        // The card behind: only the parts the front card does not cover.
        back.move(to: p(6.5, 14.5))
        back.line(to: p(5.5, 14.5))
        back.curve(to: p(3.5, 12.5), controlPoint1: p(5.5 - 2 * k, 14.5), controlPoint2: p(3.5, 12.5 + 2 * k))
        back.line(to: p(3.5, 5.5))
        back.curve(to: p(5.5, 3.5), controlPoint1: p(3.5, 5.5 - 2 * k), controlPoint2: p(5.5 - 2 * k, 3.5))
        back.line(to: p(13.5, 3.5))
        back.curve(to: p(15.5, 5.5), controlPoint1: p(13.5 + 2 * k, 3.5), controlPoint2: p(15.5, 5.5 - 2 * k))
        back.line(to: p(15.5, 6.5))
        let front = NSBezierPath(roundedRect: NSRect(x: 8.5 * s, y: 8.5 * s, width: 12 * s, height: 11 * s),
                                 xRadius: 2 * s, yRadius: 2 * s)
        let key = NSBezierPath(roundedRect: NSRect(x: 11.5 * s, y: 12 * s, width: 6 * s, height: 4 * s),
                               xRadius: 1.5 * s, yRadius: 1.5 * s)
        NSColor.black.setStroke()
        for path in [back, front, key] {
            path.lineWidth = 1.3
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
        return true
    }
    image.isTemplate = true
    return image
}
