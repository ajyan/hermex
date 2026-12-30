import SwiftUI

/// What the two of them leave in the picture, never the two themselves (DESIGN.md § The world): prints up the path
/// where snow lies, and their shoes by the door where it doesn't. Drawn in the whole scene's points.
enum BookTraces {
    case footprints, shoes

    init(on land: BookLand) { self = land == .winterSnow ? .footprints : .shoes }

    func draw(in context: GraphicsContext, isDark: Bool) {
        switch self {
        case .footprints: Self.drawFootprints(in: context, isDark: isDark)
        case .shoes: Self.drawShoes(in: context, isDark: isDark)
        }
    }

    /// The path from the page's foot to the door.
    private static let path = [
        (236, 560), (243, 540), (249, 520), (250, 502), (244, 487), (233, 473), (222, 461), (217, 448), (221, 435), (232, 426), (242, 417),
    ].map { CGPoint(x: $0.0, y: $0.1) }

    /// Two people side by side, each with a left and a right foot, smaller as they near the house.
    private static func drawFootprints(in context: GraphicsContext, isDark: Bool) {
        let hollow = BookTint(110, 130, 180), rim = BookTint(255, 255, 255)
        for (person, beside) in [-5.0, 6.0].enumerated() {
            for (index, spot) in path.enumerated() {
                let from = path[max(0, index - 1)], to = path[min(path.count - 1, index + 1)]
                let near = spot.y / 480
                var print = context
                print.translateBy(x: spot.x + beside * near, y: spot.y + (person == 0 ? 0 : 4))
                print.rotate(by: .radians(atan2(to.y - from.y, to.x - from.x) + .pi / 2))
                print.scaleBy(x: near, y: near)
                print.translateBy(x: index.isMultiple(of: 2) ? -1.7 : 1.7, y: 0)
                // The light comes from the upper left, so the far edge catches it.
                for (tint, shift) in [(isDark ? rim.moonlit : rim, 0.45), (isDark ? hollow.moonlit : hollow, 0)] {
                    print.fillOval(at: CGPoint(x: shift, y: shift - 0.9), radii: CGSize(width: 1.75, height: 2.2), tint, 0.95)
                    print.fillOval(at: CGPoint(x: shift, y: shift + 2.4), radii: CGSize(width: 1.35, height: 1.2), tint, 0.95)
                }
            }
        }
    }

    /// Two pairs of boots on the step, the second smaller.
    private static func drawShoes(in context: GraphicsContext, isDark: Bool) {
        for (x, size, tint) in [(262.0, 1.0, BookTint(62, 90, 134)), (271, 0.82, BookTint(217, 89, 63))] {
            for (step, shade) in [(0.0, 0.16), (3.4, 0)] {
                var boot = context
                boot.translateBy(x: x + step * size, y: 398)
                boot.scaleBy(x: size, y: size)
                func color(_ tint: BookTint) -> GraphicsContext.Shading { .color((isDark ? tint.moonlit : tint).color()) }
                let dark = BookTint(38, 34, 48), light = BookTint(255, 246, 232)
                boot.fill(Self.boot, with: color(tint.mixed(with: dark, shade)))
                boot.fill(Capsule().path(in: CGRect(x: -0.15, y: -6.3, width: 2.9, height: 1.1)), with: color(tint.mixed(with: light, 0.4)))
                boot.fill(Capsule().path(in: CGRect(x: -0.1, y: -0.6, width: 4.7, height: 0.7)), with: color(tint.mixed(with: dark, 0.6)))
            }
        }
    }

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
