import SwiftUI

/// What the two of them leave in the picture, never the two themselves (DESIGN.md § The world): prints up the path
/// where snow lies, and their shoes by the door where it doesn't. Drawn in the whole scene's points.
enum BookTraces {
    case footprints, shoes

    init(on land: BookLand) { self = land == .winterSnow ? .footprints : .shoes }

    /// - Parameter share: how much of `BookEntrance.footprints` has been.
    func draw(in context: GraphicsContext, isDark: Bool, share: Double = 1) {
        switch self {
        case .footprints: Self.drawFootprints(in: context, isDark: isDark, share: share)
        case .shoes: Self.drawShoes(in: context, isDark: isDark, share: share)
        }
    }

    /// The path from the page's foot to the door.
    private static let path = [
        (236, 560), (243, 540), (249, 520), (250, 502), (244, 487), (233, 473), (222, 461), (217, 448), (221, 435), (232, 426), (242, 417),
    ].map { CGPoint(x: $0.0, y: $0.1) }

    /// Two people side by side, each with a left and a right foot of their own size and stride, smaller as they near
    /// the house.
    private static func drawFootprints(in context: GraphicsContext, isDark: Bool, share: Double) {
        let whole = zip(path, path.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        // Which way the path goes at each of its points.
        let headings = path.indices.map { index in
            let from = path[max(0, index - 1)], to = path[min(path.count - 1, index + 1)]
            return atan2(to.y - from.y, to.x - from.x)
        }
        for (beside, size, stride, start) in [(-5.6, 1.0, 9.5, 0.0), (5.4, 0.8, 8.4, 3.5)] {
            var isLeft = beside < 0, next = start, walked = 0.0
            for index in path.indices.dropLast() {
                let from = path[index], to = path[index + 1]
                let length = hypot(to.x - from.x, to.y - from.y)
                while next <= walked + length {
                    let part = (next - walked) / length
                    let near = (from.y + (to.y - from.y) * part) / 480
                    var print = context
                    print.translateBy(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
                    print.rotate(by: .radians(headings[index] + (headings[index + 1] - headings[index]) * part + .pi / 2))
                    print.scaleBy(x: near, y: near)
                    print.translateBy(x: beside + (isLeft ? -1.7 : 1.7) * size, y: 0)
                    print.scaleBy(x: size, y: size)
                    // They walk side by side, so both have come as far.
                    print.opacity = BookEntrance.printed(along: next / whole, at: share)
                    if print.opacity > 0 { drawFootprint(in: print, isDark: isDark) }
                    isLeft.toggle()
                    next += stride * near
                }
                walked += length
            }
        }
    }

    /// One print, its toe up. The light comes from the upper left, so the far edge catches it.
    private static func drawFootprint(in context: GraphicsContext, isDark: Bool) {
        let hollow = BookTint(110, 130, 180), rim = BookTint(255, 255, 255)
        for (tint, shift) in [(isDark ? rim.moonlit : rim, 0.45), (isDark ? hollow.moonlit : hollow, 0)] {
            context.fillOval(at: CGPoint(x: shift, y: shift - 0.9), radii: CGSize(width: 1.35, height: 2), tint, 0.95)
            context.fillOval(at: CGPoint(x: shift, y: shift + 2.1), radii: CGSize(width: 1.05, height: 1), tint, 0.95)
        }
    }

    /// Two pairs of boots on the ground beside the step, in front of the shrubs, the second pair smaller.
    private static func drawShoes(in context: GraphicsContext, isDark: Bool, share: Double) {
        // The porch light is on for them. By day it has to be seen against the sun.
        let light = BookEntrance.setDown(boot: 0, at: share)
        if let lamp = BookArt.spots(in: .wide).glows.last {
            let warm = isDark ? BookTint(255, 200, 120) : BookTint(255, 206, 96)
            context.fillGlow(at: CGPoint(x: lamp.center.x, y: lamp.center.y + 12), radius: isDark ? 58 : 56, warm, (isDark ? 0.8 : 1.1) * light)
            context.fillGlow(at: lamp.center, radius: isDark ? 14 : 24, BookTint(255, 244, 206), (isDark ? 1 : 1.6) * light)
        }
        for (pair, (x, size, tint)) in [(261.5, 1.0, BookTint(62, 90, 134)), (272, 0.82, BookTint(217, 89, 63))].enumerated() {
            // Their shadow falls to the lower right, like the house's.
            for (reach, blur, strength) in [(5.5, 1.1, 0.3), (4, 0.4, 0.4)] {
                var shadow = context
                shadow.translateBy(x: x + (4 + reach * 0.3) * size, y: ground + 0.1)
                shadow.addFilter(.blur(radius: blur))
                shadow.fillOval(at: .zero, radii: CGSize(width: reach * size, height: 1.1 * size), BookTint(24, 26, 52), strength * BookEntrance.setDown(boot: pair * 2, at: share))
            }
            for (foot, (step, shade)) in [(0.0, 0.16), (3.4, 0)].enumerated() {
                // Set down from a hand's height, one boot after another.
                let down = BookEntrance.setDown(boot: pair * 2 + foot, at: share)
                guard down > 0 else { continue }
                var boot = context
                boot.opacity = min(1, down * 3)
                boot.translateBy(x: x + step * size, y: ground + (step == 0 ? -0.5 : 0) - 5 * (1 - down))
                boot.scaleBy(x: size, y: size)
                func color(_ tint: BookTint) -> GraphicsContext.Shading { .color((isDark ? tint.moonlit : tint).color()) }
                let dark = BookTint(38, 34, 48), light = BookTint(255, 246, 232)
                boot.fill(Self.boot, with: color(tint.mixed(with: dark, shade)))
                boot.fill(Capsule().path(in: CGRect(x: -0.15, y: -6.3, width: 2.9, height: 1.1)), with: color(tint.mixed(with: light, 0.4)))
                boot.fill(Capsule().path(in: CGRect(x: -0.1, y: -0.6, width: 4.7, height: 0.7)), with: color(tint.mixed(with: dark, 0.6)))
            }
        }
    }

    /// Where the boots stand: as far forward as the step's own foot.
    private static let ground = 405.0

    /// One boot from the side, its toe to the right, standing on y 0.
    private static let boot = Path { path in
        path.move(to: CGPoint(x: 0.1, y: -6))
        path.addLine(to: CGPoint(x: 2.6, y: -6))
        path.addQuadCurve(to: CGPoint(x: 3.1, y: -2.6), control: CGPoint(x: 2.4, y: -3.4))
        path.addQuadCurve(to: CGPoint(x: 4.5, y: -0.2), control: CGPoint(x: 4.6, y: -2.2))
        path.addLine(to: CGPoint(x: 0, y: -0.2))
        path.addQuadCurve(to: CGPoint(x: 0.1, y: -6), control: CGPoint(x: 0.35, y: -3))
    }
}
