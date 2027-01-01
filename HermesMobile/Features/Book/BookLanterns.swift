import SwiftUI

/// One light on the tree: a day he wrote, or thirty of them together.
struct BookLantern: Equatable {
    enum Kind: Equatable {
        case day, month, today
    }

    let kind: Kind
    /// Its place in `BookArt.lanternSpots`, which is the same for as long as it hangs.
    let spot: Int

    /// How many days gather in one lantern.
    static let month = 30
    /// How many days hang singly before the oldest thirty gather, which leaves the newest thirty as they are.
    private static let singles = month * 2

    /// What hangs in the tree after `count` days, oldest first. From day to day one lantern is added, and nothing else
    /// moves, except on the day when the oldest thirty single ones become one. So a day is always there, on its own or
    /// in its month's, and after five years there are about a hundred lights and not two thousand.
    static func hung(count: Int, isTodayLit: Bool) -> [BookLantern] {
        guard count > 0 else { return [] }
        let months = count < singles ? 0 : count / month - 1
        // A day's place is free again once the day has gathered, and never before.
        let gathered = (0..<months).map { BookLantern(kind: .month, spot: singles + $0) }
        let days = (months * month..<count).map { day in
            BookLantern(kind: isTodayLit && day == count - 1 ? .today : .day, spot: day % singles)
        }
        return gathered + days
    }

    /// How large it hangs. A single day's is 1.
    var size: Double {
        switch kind {
        case .day: 1
        case .month: 1.5
        case .today: 1.7
        }
    }

    /// How far its light reaches, in the whole scene's points.
    var glowRadius: Double {
        switch kind {
        case .day: 15
        case .month: 17
        case .today: 34
        }
    }

    /// Draws its light on what is around it, under every lantern: a light over a neighbor would veil it.
    func drawGlow(in context: GraphicsContext, from point: CGPoint, lit: Double, dark: Double) {
        let tint = kind == .month ? BookTint(255, 176, 88) : BookTint(255, 196, 110)
        context.fillGlow(at: CGPoint(x: point.x, y: point.y + 5 * size), radius: glowRadius, tint, (0.3 + dark * 0.7) * lit)
    }

    /// By day a flame barely shows on a bright crown, so the leaves behind today's lantern lie in shade. Under every lantern,
    /// like the glow.
    func drawShade(in context: GraphicsContext, from point: CGPoint, on land: BookLand, lit: Double, dark: Double) {
        guard kind == .today, !(land.isInLeaf && BookArt.clearLanternSpots.contains(spot)) else { return }
        let deep: BookTint
        switch land {
        case .winterBare, .winterSnow: return
        case .spring: deep = BookTint(150, 72, 108)
        case .summer: deep = BookTint(20, 66, 48)
        case .autumn: deep = BookTint(112, 42, 20)
        }
        let center = CGPoint(x: point.x, y: point.y + 5 * size)
        for radius in [14.0, 11] { context.fillGlow(at: center, radius: radius, deep, 0.85 * (1 - dark) * lit) }
    }

    /// Draws it hanging from `point`, in the whole scene's points.
    /// - Parameters:
    ///   - lit: how brightly it burns, 0 to 1.
    ///   - dark: how far day has turned to night.
    func draw(in context: GraphicsContext, from point: CGPoint, on land: BookLand, lit: Double, dark: Double) {
        func seen(_ tint: BookTint) -> BookTint { tint.mixed(with: tint.moonlit, dark * 0.8) }
        var hanging = context
        hanging.translateBy(x: point.x, y: point.y)
        hanging.scaleBy(x: size, y: size)
        let iron = seen(kind == .today ? BookTint(44, 28, 26) : BookTint(74, 50, 40))
        var string = Path()
        // Its loop goes round the twig. Below the crown's edge, the cord comes down out of the leaves.
        let isClear = BookArt.clearLanternSpots.contains(spot)
        string.move(to: CGPoint(x: 0, y: (isClear && land.isInLeaf ? -2.4 : -0.9) / size))
        string.addLine(to: CGPoint(x: 0, y: 2))
        hanging.stroke(string, with: .color(iron.color()), lineWidth: 0.6)
        // The glass, warm at its heart and deeper at its edge.
        let unlit = (heart: BookTint(150, 116, 86), edge: BookTint(110, 78, 56))
        let fire: (heart: BookTint, edge: BookTint)
        switch kind {
        case .day: fire = (BookTint(255, 240, 190), BookTint(240, 168, 72))
        case .month: fire = (BookTint(255, 226, 150), BookTint(226, 112, 44))
        case .today: fire = (BookTint(255, 249, 212), BookTint(255, 190, 84))
        }
        hanging.fill(Self.glass, with: .radialGradient(
            Gradient(colors: [unlit.heart.mixed(with: fire.heart, lit).color(), unlit.heart.mixed(with: fire.heart, lit).color(), unlit.edge.mixed(with: fire.edge, lit).color()]),
            center: CGPoint(x: 0, y: 5.5), startRadius: 0, endRadius: 3
        ))
        if kind == .today {
            // A dark frame round a bright rim, so that its outline holds on any crown.
            hanging.stroke(Self.glass, with: .color(iron.color()), lineWidth: 0.9)
            hanging.stroke(Self.glass, with: .color(unlit.edge.mixed(with: BookTint(255, 246, 206), lit).color()), lineWidth: 0.35)
        }
        hanging.stroke(Self.ribs, with: .color(iron.color(kind == .today ? 0.5 : 0.8)), lineWidth: 0.3)
        hanging.fill(Self.cap, with: .color(iron.color()))
        hanging.fill(Self.foot, with: .color(iron.color()))
        if spot.isMultiple(of: 3), kind != .today, !isClear { drawLeaves(in: hanging, on: land, seen) }
    }

    /// A few of the crown's own leaves over its shoulder, so that it hangs in the tree and not in front of it.
    private func drawLeaves(in context: GraphicsContext, on land: BookLand, _ seen: (BookTint) -> BookTint) {
        let tints: [BookTint]
        switch land {
        case .winterBare, .winterSnow: return
        case .spring: tints = [BookTint(227, 151, 175), BookTint(240, 175, 194), BookTint(250, 208, 218)]
        case .summer: tints = [BookTint(62, 127, 76), BookTint(85, 153, 79), BookTint(125, 182, 92)]
        case .autumn: tints = [BookTint(182, 88, 35), BookTint(212, 114, 42), BookTint(234, 151, 56)]
        }
        let side: Double = spot.isMultiple(of: 2) ? 1 : -1
        for (index, (x, y, turn)) in [(2.4, 2.2, 0.5), (0.9, 1.5, 0.1), (2.5, 4.3, 1.1)].enumerated() {
            var leaf = context
            leaf.translateBy(x: x * side, y: y)
            leaf.rotate(by: .radians(turn * side))
            leaf.scaleBy(x: 1 / size, y: 1 / size)
            leaf.fill(Self.leaf, with: .color(seen(tints[index]).color()))
        }
    }

    private static let glass = Path { path in
        path.move(to: CGPoint(x: -1.3, y: 2.7))
        path.addQuadCurve(to: CGPoint(x: -1.2, y: 7.8), control: CGPoint(x: -3.4, y: 5.1))
        path.addLine(to: CGPoint(x: 1.2, y: 7.8))
        path.addQuadCurve(to: CGPoint(x: 1.3, y: 2.7), control: CGPoint(x: 3.4, y: 5.1))
        path.closeSubpath()
    }

    private static let ribs = Path { path in
        for side in [-1.0, 1] {
            path.move(to: CGPoint(x: side * 0.5, y: 2.7))
            path.addQuadCurve(to: CGPoint(x: side * 0.5, y: 7.8), control: CGPoint(x: side * 1.5, y: 5.2))
        }
    }

    private static let cap = Path { path in
        path.addLines([CGPoint(x: -0.6, y: 1.5), CGPoint(x: 0.6, y: 1.5), CGPoint(x: 1.8, y: 2.9), CGPoint(x: -1.8, y: 2.9)])
        path.closeSubpath()
    }

    private static let foot = Capsule().path(in: CGRect(x: -1.4, y: 7.5, width: 2.8, height: 0.8))

    private static let leaf = Path { path in
        path.move(to: CGPoint(x: -2.3, y: 0))
        path.addQuadCurve(to: CGPoint(x: 2.3, y: 0), control: CGPoint(x: -0.4, y: -2.2))
        path.addQuadCurve(to: CGPoint(x: -2.3, y: 0), control: CGPoint(x: -0.4, y: 2.2))
    }
}
