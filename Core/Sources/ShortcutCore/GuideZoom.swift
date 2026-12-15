import CoreGraphics

/// 0.9.7: the bigger view of a guide picture ("Click to see it bigger"). The picture grows up to 1.5 times,
/// shrinks to fit the screen, and never goes under half.
public enum GuideZoom {
    /// A picture taller than wide gets its lines beside it.
    public static func linesBeside(_ natural: CGSize) -> Bool { natural.height > natural.width }

    /// Room the lines take beside a tall picture.
    public static let besideWidth: CGFloat = 340

    public static func forScreen(natural: CGSize, lines: Int, screen: CGSize) -> CGFloat {
        guard natural.width > 0, natural.height > 0 else { return 1 }
        let beside = linesBeside(natural)
        let roomWide = (screen.width - 80 - (beside ? besideWidth : 0)) / natural.width
        let roomHigh = (screen.height - 150 - (beside ? 0 : CGFloat(lines) * 24)) / natural.height
        return max(0.5, min(1.5, roomWide, roomHigh))
    }
}

/// 0.9.7: proves the numbered lines and the numbered circles of one guide part belong together.
public enum GuideCheck {
    /// Problems of one part: a numbered line with no circle, a circle with no line, a number used twice.
    public static func problems(lineNumbers: [Int], circleNumbers: [Int]) -> [String] {
        var out: [String] = []
        for n in Set(lineNumbers).subtracting(circleNumbers).sorted() { out.append("line \(n) has no circle") }
        for n in Set(circleNumbers).subtracting(lineNumbers).sorted() { out.append("circle \(n) has no line") }
        if Set(lineNumbers).count != lineNumbers.count { out.append("a line number is used twice") }
        if Set(circleNumbers).count != circleNumbers.count { out.append("a circle number is used twice") }
        return out
    }
}
