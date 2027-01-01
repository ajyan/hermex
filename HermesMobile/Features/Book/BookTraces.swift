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

    /// The path from the page's foot to the door: its middle, and how far it is trodden to either side (`PATH` in
    /// `scripts/book-art/ground.js`).
    private static let path: [(middle: CGPoint, half: Double)] = [
        (236, 560, 18.2), (243, 540, 15.9), (249, 520, 14), (250, 502, 12.4), (244, 487, 11.3), (233, 473, 10.2), (222, 461, 9.5), (217, 448, 8.8), (221, 435, 8.2),
        (232, 426, 7.8), (242, 417, 7.4),
    ].map { (CGPoint(x: $0.0, y: $0.1), $0.2) }

    /// The ground is seen at a slant, so a print is this much shorter up the page than it is long. Across the page it
    /// would lose that much of its width and be a sliver, so there it is seen a little more from above.
    private static let slant = 0.6, slantAcross = 0.8

    /// One print of the walk.
    struct Print {
        /// From the sole's own points to the scene's.
        let place: CGAffineTransform
        /// How large it is for being near, 1 halfway down the path.
        let near: Double
        /// How hard the foot came down, 0 to 1.
        let depth: Double
        /// How far up the path it is.
        let walked: Double

        var outline: Path { sole.applying(place) }
    }

    /// Two people side by side, each with a left and a right foot of their own size and stride, smaller as they near
    /// the house. No two steps are quite alike, none leaves the trodden path and none lands on another.
    static let prints: [Print] = {
        var prints: [Print] = []
        // Which way the path goes at each of its points, on the ground and not on the page.
        let headings = path.indices.map { index in
            let from = path[max(0, index - 1)].middle, to = path[min(path.count - 1, index + 1)].middle
            return atan2((to.y - from.y) / slant, to.x - from.x)
        }
        let length = zip(path, path.dropFirst()).reduce(0.0) { $0 + hypot($1.1.middle.x - $1.0.middle.x, $1.1.middle.y - $1.0.middle.y) }
        for (person, (beside, size, stride)) in [(-4.9, 1.0, 13.4), (4.6, 0.8, 11)].enumerated() {
            var random = BookRandom(seed: UInt32(41 + person * 7))
            var isLeft = person == 0, next = Double(person) * 4 + 1
            while next < length {
                let side = isLeft ? -1.0 : 1
                // Toes point along the walk and turn out a little. Where a step fell, and how hard, is its own.
                let turn = side * 0.1 + (random.next() - 0.5) * 0.12, aside = beside + side * 2.3 * size + (random.next() - 0.5) * 0.6
                let depth = 0.78 + random.next() * 0.22, long = (random.next() - 0.5) * 1.6
                // Where it would leave the path or meet another, the step falls a little sooner or later, or nearer the middle.
                var chosen: Print?
                search: for inward: Double in [1, 0.85, 0.7, 0.5] {
                    for later: Double in [0, 1, -1, 2, -2, 3, -3, 4] {
                        let print = made(walked: next + later, aside: aside * inward, turn: turn, size: size, side: side, depth: depth, headings)
                        guard isOnPath(print), !prints.contains(where: { meets($0, print) }) else { continue }
                        chosen = print
                        break search
                    }
                }
                isLeft.toggle()
                next = (chosen?.walked ?? next) + (stride + long) * (chosen?.near ?? 0.8)
                if let chosen { prints.append(chosen) }
            }
        }
        return prints
    }()

    /// Works out the prints away from the main thread, once.
    static func prepare() async { await Task.detached(priority: .userInitiated) { _ = prints }.value }

    /// Halfway down the path a print is its own size, and by the door little more than half of it.
    private static func nearness(at y: Double) -> Double { min(1.15, max(0.5, 1 + (y - 495) / 190)) }

    private static func made(walked: Double, aside: Double, turn: Double, size: Double, side: Double, depth: Double, _ headings: [Double]) -> Print {
        var index = 0, left = max(0, walked), length = 0.0
        while true {
            let (from, to) = (path[index].middle, path[index + 1].middle)
            length = hypot(to.x - from.x, to.y - from.y)
            if left <= length || index == path.count - 2 { break }
            left -= length
            index += 1
        }
        let (from, to) = (path[index].middle, path[index + 1].middle), part = min(1, left / length)
        let middle = CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part), near = nearness(at: middle.y)
        let angle = headings[index] + (headings[index + 1] - headings[index]) * part + .pi / 2
        let spot = CGPoint(x: aside, y: 0)
            .applying(CGAffineTransform(translationX: middle.x, y: middle.y).scaledBy(x: near, y: near * slant).rotated(by: angle))
        // The same way on the page, at the print's own slant.
        let across = abs(cos(angle - .pi / 2)), flat = slant + (slantAcross - slant) * across
        let along = atan2(sin(angle - .pi / 2) * slant / flat, cos(angle - .pi / 2)) + .pi / 2
        let place = CGAffineTransform(translationX: spot.x, y: spot.y)
            .scaledBy(x: near, y: near * flat).rotated(by: along + turn)
            .scaledBy(x: size * side, y: size)
        return Print(place: place, near: near, depth: depth, walked: walked)
    }

    /// All of it lies between the path's banks.
    static func isOnPath(_ print: Print) -> Bool {
        [(-0.5, -5.7), (2.5, -2.8), (1.9, 2.5), (0.1, 5.3), (-1.8, 2.5), (-2.3, -3)].allSatisfy { x, y in
            let point = CGPoint(x: x, y: y).applying(print.place)
            guard let index = path.indices.dropLast().first(where: { path[$0 + 1].middle.y <= point.y }) else { return false }
            let (near, far) = (path[index], path[index + 1]), part = (near.middle.y - point.y) / (near.middle.y - far.middle.y)
            return abs(point.x - near.middle.x - (far.middle.x - near.middle.x) * part) < (near.half + (far.half - near.half) * part) * 0.97
        }
    }

    /// They touch, or nearly.
    static func meets(_ one: Print, _ other: Print) -> Bool {
        let outline = one.outline.cgPath, around = outline.copy(strokingWithWidth: 1.4, lineCap: .round, lineJoin: .round, miterLimit: 1)
        return around.intersects(other.outline.cgPath) || outline.intersects(other.outline.cgPath)
    }

    private static func drawFootprints(in context: GraphicsContext, isDark: Bool, share: Double) {
        // They walk side by side, so both have come as far.
        let whole = (prints.map(\.walked).max() ?? 0) + 1
        for step in prints {
            var print = context
            print.opacity *= BookEntrance.printed(along: step.walked / whole, at: share)
            if print.opacity > 0 { drawFootprint(step, in: print, isDark: isDark) }
        }
    }

    /// One print pressed into the snow. The light comes low from the upper left, so the wall on that side is in shade
    /// and the far rim catches it. Further off it is fainter.
    private static func drawFootprint(_ step: Print, in context: GraphicsContext, isDark: Bool) {
        func seen(_ tint: BookTint) -> BookTint { isDark ? tint.snowlit.mixed(with: BookTint(28, 30, 78), 0.34 - tint.red / 750) : tint }
        let print = step.outline, near = step.near, depth = step.depth, strength = min(1, 0.66 + max(0, near - 0.6) * 0.8) * (isDark ? min(1, depth + 0.1) : depth)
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
        let close = BookLight.eased((near - 0.78) / 0.14)
        if close > 0 {
            snow.stroke(tread.applying(step.place), with: .color(seen(BookTint(104, 122, 176)).color(0.5 * strength * close)), lineWidth: 0.55 * near)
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
