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
    private static let wood = BookTint(156, 107, 76), gold = BookTint(247, 206, 126)

    /// It hangs from the curtain rod. What hangs from its bar leans on its own, a little later.
    private static func draw(in context: GraphicsContext, lean: (bar: Double, things: Double), isDark: Bool) {
        func color(_ tint: BookTint) -> GraphicsContext.Shading { .color((isDark ? tint.moonlit : tint).color()) }
        func line(_ context: GraphicsContext, _ make: (inout Path) -> Void) {
            context.stroke(Path(make), with: color(wood), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
        func turned(_ context: GraphicsContext, about point: CGPoint, _ angle: Double) -> GraphicsContext {
            var context = context
            context.translateBy(x: point.x, y: point.y)
            context.rotate(by: .radians(angle))
            context.translateBy(x: -point.x, y: -point.y)
            return context
        }
        line(context) { $0.addLines([CGPoint(x: 196, y: 0), CGPoint(x: 196, y: 66)]) }
        let bar = turned(context, about: CGPoint(x: 196, y: 66), lean.bar)
        line(bar) { $0.addLines([CGPoint(x: 196, y: 66), CGPoint(x: 196, y: 130)]) }
        line(bar) {
            $0.move(to: CGPoint(x: 136, y: 142))
            $0.addQuadCurve(to: CGPoint(x: 256, y: 142), control: CGPoint(x: 196, y: 120))
        }
        for (x, top, foot) in [(136.0, 142.0, 176.0), (174, 133, 194), (218, 133, 172), (256, 142, 186)] {
            let thing = turned(bar, about: CGPoint(x: x, y: top), lean.things)
            line(thing) { $0.addLines([CGPoint(x: x, y: top), CGPoint(x: x, y: foot)]) }
            switch x {
            case 136: thing.fill(star(at: CGPoint(x: 136, y: 184), radius: 10), with: color(gold))
            case 256: thing.fill(star(at: CGPoint(x: 256, y: 196), radius: 11), with: color(gold))
            case 174: thing.fill(ball(x: 174, y: 204, radius: 10), with: color(BookTint(255, 230, 168)))
            default:
                for (x, y, radius) in [(210.0, 180.0, 8.0), (219, 175, 10), (229, 180, 8)] {
                    thing.fill(ball(x: x, y: y, radius: radius), with: color(BookTint(255, 255, 255)))
                }
            }
        }
    }

    private static func ball(x: Double, y: Double, radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private static func star(at center: CGPoint, radius: Double) -> Path {
        Path { path in
            path.addLines((0..<10).map { index in
                let angle = Double(index) * .pi / 5 - .pi / 2, reach = index.isMultiple(of: 2) ? radius : radius / 2
                return CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach)
            })
            path.closeSubpath()
        }
    }
}
