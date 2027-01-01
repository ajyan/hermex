import SwiftUI

/// The mobile over her crib, as the room's picture had it, drawn here so that it can stir (`BookEntrance.mobile`).
struct BookMobile: View {
    /// How far night has turned to day.
    let day: Double

    var body: some View {
        BookArriving(entrance: .mobile) { share in
            Canvas { context, size in
                context.scaleBy(x: size.width / Self.size.width, y: size.width / Self.size.width)
                let lean = (bar: BookEntrance.swing(share), things: BookEntrance.swingBelow(share))
                if day < 1 { Self.draw(in: context, lean: lean, isDark: true) }
                if day == 1 { return Self.draw(in: context, lean: lean, isDark: false) }
                context.opacity = day
                context.drawLayer { Self.draw(in: $0, lean: lean, isDark: false) }
            }
        }
        .aspectRatio(Self.size, contentMode: .fit)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The part of the room it hangs in, from the top.
    private static let size = CGSize(width: BookArt.size.width, height: 220)
    private static let wood = BookTint(156, 107, 76), gold = BookTint(247, 200, 112), milk = BookTint(250, 244, 238), cream = BookTint(255, 230, 168)
    private static let shade = BookTint(92, 52, 62), light = BookTint(255, 252, 240), lamp = BookTint(255, 196, 120)

    /// It hangs from the curtain rod. What hangs from its bar leans on its own, a little later. Its pieces are stuffed
    /// felt, round like the furniture: lit by the window from the upper left, and after dark by the lamp from the lower right.
    private static func draw(in context: GraphicsContext, lean: (bar: Double, things: Double), isDark: Bool) {
        func seen(_ tint: BookTint) -> BookTint { isDark ? tint.moonlit.mixed(with: tint, 0.24) : tint }
        func line(_ context: GraphicsContext, width: Double = 1, _ make: (inout Path) -> Void) {
            context.stroke(Path(make), with: .color(seen(wood).color()), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        func turned(_ context: GraphicsContext, about point: CGPoint, _ angle: Double) -> GraphicsContext {
            var context = context
            context.translateBy(x: point.x, y: point.y)
            context.rotate(by: .radians(angle))
            context.translateBy(x: -point.x, y: -point.y)
            return context
        }
        /// A soft solid: its color, the side away from the light, and the light on it.
        func stuffed(_ context: GraphicsContext, _ shape: Path, _ tint: BookTint, at center: CGPoint, radius: Double) {
            let toLight = isDark ? 1.0 : -1
            let lit = isDark ? tint.mixed(with: lamp, 0.45) : tint.mixed(with: light, 0.75), far = isDark ? seen(tint).mixed(with: shade.moonlit, 0.3) : tint.mixed(with: shade, 0.34)
            context.fill(shape, with: .radialGradient(
                Gradient(stops: [.init(color: lit.color(), location: 0), .init(color: (isDark ? seen(tint).mixed(with: lamp, 0.3) : tint).color(), location: 0.45), .init(color: far.color(), location: 1)]),
                center: CGPoint(x: center.x + toLight * radius * 0.42, y: center.y + toLight * radius * 0.5), startRadius: 0, endRadius: radius * 1.75
            ))
        }
        line(context) { $0.addLines([CGPoint(x: 196, y: 0), CGPoint(x: 196, y: 66)]) }
        var bar = turned(context, about: CGPoint(x: 196, y: 66), lean.bar)
        // High in the window, so that what hangs from it is against the sky and not in the tree.
        bar.translateBy(x: 0, y: -18)
        line(bar) { $0.addLines([CGPoint(x: 196, y: 66), CGPoint(x: 196, y: 130)]) }
        // The bar is a turned stick, dark below and light above, with a bead where it hangs.
        for (tint, width, rise) in [(seen(wood.mixed(with: shade, 0.5)), 3.2, 0.5), (seen(wood), 2.5, 0), (seen(wood.mixed(with: light, 0.45)), 0.8, isDark ? 0.6 : -0.7)] {
            bar.stroke(Path {
                $0.move(to: CGPoint(x: 134, y: 142.5 + rise))
                $0.addQuadCurve(to: CGPoint(x: 258, y: 142.5 + rise), control: CGPoint(x: 196, y: 119 + rise))
            }, with: .color(tint.color()), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        stuffed(bar, ball(x: 196, y: 130, radius: 3.4), wood, at: CGPoint(x: 196, y: 130), radius: 3.4)
        for (x, top, foot) in [(136.0, 142.0, 152.0), (174, 133, 156), (218, 133, 146), (256, 142, 158)] {
            let thing = turned(bar, about: CGPoint(x: x, y: top), lean.things)
            line(thing, width: 0.8) { $0.addLines([CGPoint(x: x, y: top), CGPoint(x: x, y: foot)]) }
            switch x {
            case 136: stuffed(thing, star(at: CGPoint(x: 136, y: 160), radius: 11), gold, at: CGPoint(x: 136, y: 160), radius: 9)
            case 256: stuffed(thing, star(at: CGPoint(x: 256, y: 168), radius: 12), gold, at: CGPoint(x: 256, y: 168), radius: 10)
            case 174: stuffed(thing, ball(x: 174, y: 166, radius: 10), cream, at: CGPoint(x: 174, y: 166), radius: 10)
            default:
                // One cushion with a flat foot, its puffs only hinted at by the light on each.
                let puffs = [(208.5, 155.0, 7.5), (230, 155.5, 7), (219.5, 151, 10)]
                var cloud = Capsule().path(in: CGRect(x: 201.5, y: 154, width: 35, height: 9))
                for (x, y, radius) in puffs { cloud = cloud.union(ball(x: x, y: y, radius: radius)) }
                stuffed(thing, cloud, milk, at: CGPoint(x: 219, y: 154), radius: 13)
                var inside = thing
                inside.clip(to: cloud)
                for (x, y, radius) in puffs {
                    let side = isDark ? 1.0 : -1
                    inside.fillGlow(at: CGPoint(x: x + side * radius * 0.35, y: y + side * radius * 0.4), radius: radius * 0.95, isDark ? milk.mixed(with: lamp, 0.45) : light, isDark ? 0.5 : 0.85)
                }
            }
        }
    }

    private static func ball(x: Double, y: Double, radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    /// Five points, each rounded as a stuffed one is.
    private static func star(at center: CGPoint, radius: Double) -> Path {
        let corners = (0..<10).map { index in
            let angle = Double(index) * .pi / 5 - .pi / 2, reach = index.isMultiple(of: 2) ? radius : radius * 0.56
            return CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach)
        }
        return Path { path in
            path.move(to: CGPoint(x: (corners[9].x + corners[0].x) / 2, y: (corners[9].y + corners[0].y) / 2))
            for index in corners.indices { path.addArc(tangent1End: corners[index], tangent2End: corners[(index + 1) % 10], radius: index.isMultiple(of: 2) ? 1.6 : 2.4) }
            path.closeSubpath()
        }
    }
}
