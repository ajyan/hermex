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

    /// The ground is seen at a slant, so a print is this much shorter up the page than it is long. Across the page it
    /// would lose that much of its width and be a sliver, so there it is seen a little more from above.
    private static let slant = 0.6, slantAcross = 0.8

    /// Two people side by side, each with a left and a right foot of their own size and stride, smaller as they near
    /// the house. No two steps are quite alike.
    private static func drawFootprints(in context: GraphicsContext, isDark: Bool, share: Double) {
        let whole = zip(path, path.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        // Which way the path goes at each of its points, on the ground and not on the page.
        let headings = path.indices.map { index in
            let from = path[max(0, index - 1)], to = path[min(path.count - 1, index + 1)]
            return atan2((to.y - from.y) / slant, to.x - from.x)
        }
        for (person, (beside, size, stride)) in [(-5.2, 1.0, 13.4), (4.9, 0.8, 11)].enumerated() {
            var random = BookRandom(seed: UInt32(41 + person * 7))
            var isLeft = person == 0, next = Double(person) * 4, walked = 0.0
            for index in path.indices.dropLast() {
                let from = path[index], to = path[index + 1]
                let length = hypot(to.x - from.x, to.y - from.y)
                while next <= walked + length {
                    let part = (next - walked) / length
                    let near = (from.y + (to.y - from.y) * part) / 480
                    let angle = headings[index] + (headings[index + 1] - headings[index]) * part + .pi / 2
                    let side = isLeft ? -1.0 : 1
                    // Toes point along the walk and turn out a little. Where a step fell, and how hard, is its own.
                    let turn = side * 0.1 + (random.next() - 0.5) * 0.12, aside = beside * near + side * 2.5 * size + (random.next() - 0.5) * 0.7
                    let long = (random.next() - 0.5) * 1.4, depth = 0.78 + random.next() * 0.22
                    let ground = CGAffineTransform(translationX: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
                        .scaledBy(x: near, y: near * slant).rotated(by: angle)
                    let spot = CGPoint(x: aside, y: long).applying(ground)
                    // The same way on the page, at the print's own slant.
                    let across = abs(cos(angle - .pi / 2)), flat = slant + (slantAcross - slant) * across
                    let along = atan2(sin(angle - .pi / 2) * slant / flat, cos(angle - .pi / 2)) + .pi / 2
                    let place = CGAffineTransform(translationX: spot.x, y: spot.y)
                        .scaledBy(x: near, y: near * flat).rotated(by: along + turn)
                        .scaledBy(x: size * side, y: size)
                    // They walk side by side, so both have come as far.
                    var print = context
                    print.opacity *= BookEntrance.printed(along: next / whole, at: share)
                    if print.opacity > 0 { drawFootprint(place, in: print, near: near, depth: depth, isDark: isDark) }
                    isLeft.toggle()
                    next += (stride + (random.next() - 0.5) * 1.6) * near
                }
                walked += length
            }
        }
    }

    /// One print pressed into the snow. The light comes low from the upper left, so the wall on that side is in shade
    /// and the far rim catches it. Further off it is fainter.
    private static func drawFootprint(_ place: CGAffineTransform, in context: GraphicsContext, near: Double, depth: Double, isDark: Bool) {
        func seen(_ tint: BookTint) -> BookTint { isDark ? tint.snowlit.mixed(with: BookTint(28, 30, 78), 0.34 - tint.red / 750) : tint }
        let print = sole.applying(place), strength = min(1, max(0.62, (near - 0.86) * 2.2 + 0.62)) * (isDark ? min(1, depth + 0.1) : depth)
        var snow = context
        // The snow it pushed up, in the light.
        snow.fill(print.applying(.init(translationX: 0.5 * near, y: 0.5 * near)), with: .color(seen(BookTint(255, 255, 255)).color(0.95 * strength)))
        let box = print.boundingRect
        snow.fill(print, with: .linearGradient(
            Gradient(colors: [BookTint(160, 176, 214), BookTint(186, 200, 229), BookTint(212, 221, 240)].map { seen($0).color(strength) }),
            startPoint: CGPoint(x: box.minX, y: box.minY), endPoint: CGPoint(x: box.maxX, y: box.maxY)
        ))
        // The shaded wall, softer the further it reaches in.
        snow.clip(to: print)
        for reach in [0.95, 0.62, 0.3] {
            var wall = Path(box.insetBy(dx: -4, dy: -4))
            wall.addPath(print.applying(.init(translationX: reach * near, y: reach * 0.8 * near)))
            snow.fill(wall, with: .color(seen(BookTint(112, 130, 182)).color(0.3 * strength)), style: FillStyle(eoFill: true))
        }
        // The bars of the tread, as far off as they can still be told apart.
        let close = BookLight.eased((near - 0.9) / 0.12)
        if close > 0 {
            snow.stroke(tread.applying(place), with: .color(seen(BookTint(104, 122, 176)).color(0.5 * strength * close)), lineWidth: 0.55 * near)
        }
    }

    /// The sole of a right winter boot, its toe up: a broad forefoot that runs back nearly straight, and a short heel of
    /// its own behind it, with untrodden snow between.
    private static let sole = Path { path in
        path.move(to: CGPoint(x: -0.5, y: -5.7))
        path.addCurve(to: CGPoint(x: 2.55, y: -2.7), control1: CGPoint(x: 1.5, y: -5.8), control2: CGPoint(x: 2.55, y: -4.6))
        path.addCurve(to: CGPoint(x: 1.95, y: 1.1), control1: CGPoint(x: 2.55, y: -1.2), control2: CGPoint(x: 2, y: -0.4))
        path.addQuadCurve(to: CGPoint(x: -1.75, y: 1.1), control: CGPoint(x: 0.1, y: 1.6))
        path.addCurve(to: CGPoint(x: -2.3, y: -3), control1: CGPoint(x: -1.75, y: -0.4), control2: CGPoint(x: -2.25, y: -1.3))
        path.addCurve(to: CGPoint(x: -0.5, y: -5.7), control1: CGPoint(x: -2.35, y: -4.7), control2: CGPoint(x: -1.7, y: -5.65))
        path.closeSubpath()
        path.move(to: CGPoint(x: -1.8, y: 2.45))
        path.addQuadCurve(to: CGPoint(x: 1.95, y: 2.45), control: CGPoint(x: 0.1, y: 2.9))
        path.addCurve(to: CGPoint(x: 0.1, y: 5.3), control1: CGPoint(x: 2.1, y: 4.4), control2: CGPoint(x: 1.5, y: 5.3))
        path.addCurve(to: CGPoint(x: -1.8, y: 2.45), control1: CGPoint(x: -1.35, y: 5.3), control2: CGPoint(x: -1.95, y: 4.4))
        path.closeSubpath()
    }

    private static let tread = Path { path in
        for (y, half) in [(-3.9, 1.45), (-2.3, 1.75), (-0.7, 1.45), (3.9, 1.0)] {
            path.move(to: CGPoint(x: 0.1 - half, y: y))
            path.addQuadCurve(to: CGPoint(x: 0.1 + half, y: y), control: CGPoint(x: 0.1, y: y - 0.5))
        }
    }

    /// Two pairs of boots on the ground beside the step, in front of the shrubs, the second pair smaller.
    private static func drawShoes(in context: GraphicsContext, isDark: Bool, share: Double) {
        // The porch light is on for them. By day it has to be seen against the sun.
        let light = BookEntrance.setDown(boot: 0, at: share)
        if let lamp = BookArt.spots(in: .wide).glows.last {
            if isDark {
                context.fillGlow(at: CGPoint(x: lamp.center.x, y: lamp.center.y + 12), radius: 58, BookTint(255, 200, 120), 0.8 * light)
                context.fillGlow(at: lamp.center, radius: 14, BookTint(255, 244, 206), light)
            } else {
                // A lamp by day lights the wall it hangs on and the step under it, and not the hill behind.
                var near = context
                near.clip(to: Path { $0.addRects([CGRect(x: 180, y: 330, width: 86, height: 68), CGRect(x: 180, y: 398, width: 130, height: 20)]) })
                near.fillGlow(at: CGPoint(x: lamp.center.x, y: lamp.center.y + 3), radius: 22, BookTint(255, 206, 96), 1.1 * light)
                near.fillGlow(at: lamp.center, radius: 8, BookTint(255, 244, 206), 1.6 * light)
            }
        }
        for (pair, (x, size, tint)) in [(266.5, 1.15, BookTint(66, 96, 142)), (278.5, 0.94, BookTint(212, 88, 64))].enumerated() {
            // Their shadow falls to the lower right, like the house's.
            for (reach, blur, strength) in [(6.2, 1.1, 0.3), (4.6, 0.4, 0.4)] {
                var shadow = context
                shadow.translateBy(x: x + (4 + reach * 0.3) * size, y: ground + 0.1)
                shadow.addFilter(.blur(radius: blur))
                shadow.fillOval(at: .zero, radii: CGSize(width: reach * size, height: 1.1 * size), BookTint(24, 26, 52), strength * BookEntrance.setDown(boot: pair * 2, at: share))
            }
            for (foot, (step, shade)) in [(0.0, 0.2), (3.5, 0)].enumerated() {
                // Set down from a hand's height, one boot after another.
                let down = BookEntrance.setDown(boot: pair * 2 + foot, at: share)
                guard down > 0 else { continue }
                var boot = context
                boot.opacity = min(1, down * 3)
                boot.translateBy(x: x + step * size, y: ground + (step == 0 ? -0.7 : 0) - 5 * (1 - down))
                boot.scaleBy(x: size, y: size)
                drawBoot(in: boot, tint.mixed(with: BookTint(38, 34, 48), shade), isDark: isDark)
            }
        }
    }

    /// One rubber boot from the side, lit from the upper left: a round toe, a turned cuff with its dark opening, a sole.
    private static func drawBoot(in context: GraphicsContext, _ tint: BookTint, isDark: Bool) {
        func seen(_ tint: BookTint) -> Color { (isDark ? tint.moonlit : tint).color() }
        let dark = BookTint(34, 28, 48), light = BookTint(255, 246, 232)
        context.fill(boot, with: .linearGradient(
            Gradient(colors: [tint.mixed(with: light, 0.3), tint, tint.mixed(with: dark, 0.38)].map(seen)),
            startPoint: CGPoint(x: 0, y: -5), endPoint: CGPoint(x: 4.2, y: -1)
        ))
        // The toe's own roundness, and the long light down the shaft.
        context.fill(Path(ellipseIn: CGRect(x: 2.7, y: -2.25, width: 1.5, height: 0.75)), with: .color(seen(tint.mixed(with: light, 0.5)).opacity(0.75)))
        var shine = Path()
        shine.move(to: CGPoint(x: 0.75, y: -5.4))
        shine.addQuadCurve(to: CGPoint(x: 0.85, y: -2), control: CGPoint(x: 0.95, y: -3.6))
        context.stroke(shine, with: .color(seen(tint.mixed(with: light, 0.55)).opacity(0.8)), style: StrokeStyle(lineWidth: 0.42, lineCap: .round))
        context.fill(Path(ellipseIn: CGRect(x: 0.1, y: -7, width: 2.7, height: 0.95)), with: .color(seen(tint.mixed(with: dark, 0.72))))
        context.fill(cuff, with: .linearGradient(
            Gradient(colors: [tint.mixed(with: light, 0.62), tint.mixed(with: light, 0.28)].map(seen)),
            startPoint: CGPoint(x: 0, y: -6), endPoint: CGPoint(x: 2.9, y: -6)
        ))
        context.fill(bootSole, with: .color(seen(tint.mixed(with: dark, 0.66))))
    }

    /// Where the boots stand: a little in front of the shrubs, clear of the step.
    private static let ground = 406.5

    /// One boot from the side, its toe to the right, standing on y 0.
    private static let boot = Path { path in
        path.move(to: CGPoint(x: 0.05, y: -6.4))
        path.addLine(to: CGPoint(x: 2.85, y: -6.4))
        path.addCurve(to: CGPoint(x: 3.35, y: -2.75), control1: CGPoint(x: 2.65, y: -4.8), control2: CGPoint(x: 2.5, y: -3.1))
        path.addCurve(to: CGPoint(x: 5.1, y: -0.3), control1: CGPoint(x: 4.5, y: -2.6), control2: CGPoint(x: 5.3, y: -1.7))
        path.addLine(to: CGPoint(x: 0.1, y: -0.3))
        path.addCurve(to: CGPoint(x: 0.05, y: -6.4), control1: CGPoint(x: -0.35, y: -2), control2: CGPoint(x: 0.35, y: -4))
    }

    /// The front of the turned cuff, under the opening.
    private static let cuff = Path { path in
        path.move(to: CGPoint(x: -0.05, y: -6.55))
        path.addQuadCurve(to: CGPoint(x: 2.95, y: -6.55), control: CGPoint(x: 1.45, y: -5.75))
        path.addLine(to: CGPoint(x: 2.85, y: -5.55))
        path.addQuadCurve(to: CGPoint(x: 0.05, y: -5.55), control: CGPoint(x: 1.45, y: -4.8))
        path.closeSubpath()
    }

    /// Thick under the heel and the ball, with the arch between.
    private static let bootSole = Path { path in
        path.move(to: CGPoint(x: -0.05, y: -0.75))
        path.addLine(to: CGPoint(x: 5.15, y: -0.75))
        path.addQuadCurve(to: CGPoint(x: 4.9, y: 0), control: CGPoint(x: 5.35, y: -0.05))
        path.addLine(to: CGPoint(x: 2.5, y: 0))
        path.addLine(to: CGPoint(x: 2.1, y: -0.32))
        path.addLine(to: CGPoint(x: 1.7, y: 0))
        path.addLine(to: CGPoint(x: 0.1, y: 0))
        path.closeSubpath()
    }
}
