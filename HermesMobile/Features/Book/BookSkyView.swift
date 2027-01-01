import SwiftUI

/// The sky behind the land: its colors, stars, sun or moon, clouds and lightning. Everything is drawn
/// in the points of the whole scene (`BookArt.size`), so a closer scene draws it through its own camera.
struct BookSky {
    let light: BookLight
    let air: BookAir
    /// Four colors from the top of the sky down to the horizon.
    let colors: [BookTint]

    init(light: BookLight, air: BookAir) {
        self.light = light
        self.air = air
        colors = Self.night.indices.map { index in
            let gray = Self.grayNight[index].mixed(with: Self.grayDay[index], light.day)
            return Self.night[index]
                .mixed(with: Self.day[index], light.day)
                .mixed(with: Self.gold[index], light.gold * 0.88 * (1 - air.cloud * 0.55))
                .mixed(with: gray, air.cloud * 0.82)
                .mixed(with: BookTint(38, 42, 66), air.storm * 0.55)
        }
    }

    /// Fills the whole scene. The colors stay put at every zoom.
    func drawColors(in context: GraphicsContext) {
        context.fill(
            Path(CGRect(origin: .zero, size: BookArt.size)),
            with: .linearGradient(Gradient(colors: colors.map { $0.color() }), startPoint: .zero, endPoint: CGPoint(x: 0, y: 370))
        )
    }

    /// The sun and moon are only in `wide` and `yard`: the closer scenes look below them, and `far` has no room.
    /// - Parameter sun: how much of `BookEntrance.sun` has been.
    func drawContents(in context: GraphicsContext, scene: BookScene, sun: Double = 1) {
        drawStars(in: context, scene: scene)
        let glow = BookEntrance.sunGlow(sun)
        if scene == .wide || scene == .yard { drawSunOrMoon(in: context, out: sun) }
        drawClouds(in: context, scene: scene)
        if scene == .wide || scene == .yard, !light.isSunUp, air.cloud <= 0.55 {
            // Its light on the clouds that pass before it.
            context.fillGlow(at: sunOrMoon, radius: 58, BookTint(255, 232, 196), 0.55 * glow)
        }
        if scene == .wide, air.cloud > 0.55 {
            // The brighter patch where the sun or moon is behind the cloud.
            let tint = light.day > 0.4 ? BookTint(255, 250, 230) : BookTint(220, 214, 240)
            context.fillGlow(at: sunOrMoon, radius: 70 * (0.4 + 0.6 * glow), tint, 0.75 * glow)
        }
    }

    private var sunOrMoon: CGPoint { light.sunOrMoon }

    private func drawStars(in context: GraphicsContext, scene: BookScene) {
        let dark = 1 - light.day
        guard dark > 0.35, air.cloud < 0.8 else { return }
        var random = BookRandom(seed: 12)
        let strength = (dark - 0.35) * 1.5 * (1 - air.cloud)
        var drawn: [CGPoint] = []
        for _ in 0..<46 {
            let center = CGPoint(x: random.next() * BookArt.size.width, y: 20 + random.next() * 250)
            let glow = 5 + random.next() * 7
            let size = 0.45 + (random.next() + random.next()) * 0.3, radii = CGSize(width: size, height: size)
            // None shines through the moon, or among the twigs, where it would pass for a lantern.
            guard hypot(center.x - sunOrMoon.x, center.y - sunOrMoon.y) > 30, !Self.isInCrown(center, of: scene) else { continue }
            // Two close together would be a pair of eyes.
            guard drawn.allSatisfy({ hypot($0.x - center.x, $0.y - center.y) > 12 }) else { continue }
            drawn.append(center)
            context.fillGlow(at: center, radius: glow, BookTint(255, 236, 200), strength * 0.6)
            context.fillOval(at: center, radii: radii, BookTint(255, 246, 220), strength)
        }
    }

    /// The tree's crown, with a little room about it. From far back the sky is drawn in the page's points, and the tree
    /// stands lower on some pages.
    private static func isInCrown(_ point: CGPoint, of scene: BookScene) -> Bool {
        if scene == .far { return (185...290).contains(point.x) && point.y < 230 }
        return pow((point.x - 96) / 104, 2) + pow((point.y - 268) / 98, 2) < 1
    }

    private func drawSunOrMoon(in context: GraphicsContext, out: Double) {
        let center = sunOrMoon, isSun = light.isSunUp, glow = BookEntrance.sunGlow(out)
        let clear = 1 - BookLight.eased((air.cloud - 0.4) / 0.4)
        var context = context
        context.opacity = clear * glow
        guard context.opacity > 0 else { return }
        context.fillGlow(
            at: center, radius: (isSun ? 120 : 100) * (0.4 + 0.6 * glow), isSun ? BookTint(255, 224, 150).mixed(with: BookTint(255, 176, 104), light.gold) : BookTint(255, 230, 190), 0.95
        )
        // The lower the sun, the deeper its color.
        let face = isSun
            ? zip([BookTint(255, 253, 240), BookTint(255, 233, 168), BookTint(255, 200, 104)], [BookTint(255, 240, 200), BookTint(255, 196, 112), BookTint(248, 142, 74)])
                .map { $0.mixed(with: $1, light.gold * 0.9) }
            : [BookTint(255, 249, 230), BookTint(255, 235, 194), BookTint(239, 203, 148)]
        let shown = BookEntrance.sunFace(out)
        if shown < 1 {
            // The light gathers where the face will be, so that it comes out of the light and not as a gray disc.
            for radius in [46.0, 64] { context.fillGlow(at: center, radius: radius, BookTint(255, 246, 220), 1 - pow(shown, 3)) }
        }
        let opacity = clear * shown
        guard opacity > 0 else { return }
        context.opacity = opacity
        context.withCGContext { cg in
            cg.setAlpha(opacity)
            cg.addEllipse(in: CGRect(x: center.x - 27, y: center.y - 27, width: 54, height: 54))
            cg.clip()
            // Lit from the upper left: the bright middle sits off center.
            cg.drawBookGradient(
                face.map { ($0, 1) }, at: [0, 0.5, 1],
                from: CGPoint(x: center.x - 6, y: center.y - 6), 0, to: center, 34
            )
        }
        guard !isSun else { return }
        var seas = context
        seas.clip(to: Path(ellipseIn: CGRect(x: center.x - 27, y: center.y - 27, width: 54, height: 54)))
        seas.translateBy(x: center.x, y: center.y)
        seas.addFilter(.blur(radius: 4))
        seas.fill(Self.seas, with: .color(BookTint(206, 164, 116).color(0.24)))
    }

    /// The moon's dark seas, one faint shade down its right side with a ragged shore: no marks that could make a face.
    private static let seas = Path { path in
        path.move(to: CGPoint(x: 6, y: -34))
        for (x, y, bendX, bendY) in [(9.0, -14.0, 3.0, -21.0), (4, -4, 14, -6), (10, 5, 1, 3), (3, 13, 13, 11), (-3, 34, -4, 17)] {
            path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: bendX, y: bendY))
        }
        path.addLines([CGPoint(x: -3, y: 34), CGPoint(x: 40, y: 34), CGPoint(x: 40, y: -34)])
        path.closeSubpath()
    }

    /// One bolt from the cloud to the far hill, narrow at both ends, with two short forks, in its own light.
    /// Drawn over the storm's shade, which would gray it. It strikes once as the page lands, and a trace of it stays.
    static func drawLightning(in context: GraphicsContext, strength: Double) {
        guard strength > 0 else { return }
        var context = context
        context.opacity = strength
        let strike: [(x: Double, y: Double, half: Double)] = [
            (322, 128, 0.2), (312, 160, 1.9), (320, 168, 2), (303, 208, 1.9), (311, 215, 1.7), (294, 262, 1.3), (300, 268, 1), (290, 330, 0.1),
        ]
        let forks: [[(x: Double, y: Double, half: Double)]] = [
            [(304, 207, 1.3), (288, 220, 0.9), (290, 227, 0.7), (272, 246, 0.1)],
            [(311, 215, 1.1), (322, 232, 0.8), (319, 238, 0.6), (330, 257, 0.1)],
        ]
        context.fillGlow(at: CGPoint(x: 314, y: 168), radius: 96, BookTint(226, 224, 255), 0.7)
        var bolt = Path()
        for branch in [strike] + forks {
            bolt.addLines(branch.map { CGPoint(x: $0.x - $0.half, y: $0.y) } + branch.reversed().map { CGPoint(x: $0.x + $0.half, y: $0.y) })
            bolt.closeSubpath()
        }
        var halo = context
        halo.addFilter(.blur(radius: 5))
        halo.stroke(bolt, with: .color(BookTint(214, 210, 255).color(0.8)), lineWidth: 4)
        context.fill(bolt, with: .color(BookTint(255, 250, 230).color()))
    }

    /// The sky at the height of the phone's clock, which every scene but her room shows there: its colors, then an overcast's
    /// ceiling, the shade under heavy cloud, and fog, each as it is drawn.
    var behindClock: BookTint {
        let (top, low) = cloudTones, shade = Self.shade(of: air), tint = Self.cloudShade
        let sky = colors[0].mixed(with: colors[1], 0.27).mixed(with: top.mixed(with: low, 0.35), ceiling * 0.5)
        return BookTint(
            sky.red * (1 - shade + shade * tint.red / 255), sky.green * (1 - shade + shade * tint.green / 255),
            sky.blue * (1 - shade + shade * tint.blue / 255)
        ).mixed(with: BookTint(112, 114, 166).mixed(with: BookTint(238, 241, 244), light.day), air.fog * 0.1)
    }

    /// The shade `BookWorldView` lays over everything under cloud.
    static let cloudShade = BookTint(120, 132, 166)
    /// How strong it is, over 40% cloud.
    static func shade(of air: BookAir) -> Double { max(0, air.cloud - 0.4) * (0.38 + air.storm * 0.55) }

    /// How much lightning a storm has, for a share of its page's landing: a flash that fades to the trace.
    static func lightning(storm: Double, at share: Double) -> Double {
        let flash = BookLight.eased(share / 0.06) * (1 - BookLight.eased((share - 0.06) / 0.5))
        return BookLight.eased((storm - 0.5) / 0.3) * (0.3 + 0.7 * flash)
    }

    // MARK: Clouds

    /// How much of an overcast there is.
    private var ceiling: Double { BookLight.eased((air.cloud - 0.5) / 0.35) }

    /// The lit top of a cloud, and its underside.
    private var cloudTones: (top: BookTint, low: BookTint) {
        let cloud = air.cloud, day = light.day, warm = light.gold * 0.7 * (1 - cloud)
        let top = BookTint(200, 186, 236).moonlit
            .mixed(with: BookTint(255, 255, 255), day)
            .mixed(with: BookTint(255, 206, 180), warm)
            .mixed(with: BookTint(166, 176, 194), cloud * 0.45 * day)
            .mixed(with: BookTint(92, 98, 124), air.storm * 0.7)
        let low = BookTint(58, 58, 104)
            .mixed(with: BookTint(176, 192, 216), day)
            .mixed(with: BookTint(206, 130, 150), warm)
            .mixed(with: BookTint(122, 134, 160), cloud * 0.5 * day)
            .mixed(with: BookTint(48, 52, 78), air.storm * 0.7)
        return (top, low)
    }

    private func drawClouds(in context: GraphicsContext, scene: BookScene) {
        let cloud = air.cloud, (top, low) = cloudTones
        let ceiling = self.ceiling
        if ceiling > 0 { drawCeiling(in: context, strength: ceiling, top: top, low: low) }

        var random = BookRandom(seed: 33)
        let opacity = (0.9 - ceiling * 0.25) * (0.5 + min(0.5, cloud * 2))
        context.withCGContext { cg in
            for index in 0..<9 {
                let seeded = CGPoint(x: random.next() * 450 - 30, y: 112 + Double(index % 4) * 32 + random.next() * 16)
                let scale = 0.7 + random.next() * 0.65 + cloud * 0.5
                let here = Self.cloudStrength(index, at: cloud)
                guard here > 0 else { continue }
                Self.drawCloud(in: cg, at: Self.place(ofCloud: index, seeded: seeded, in: scene), scale: scale, index: index, top: top, low: low, opacity: opacity * here, moon: light.isSunUp ? nil : sunOrMoon)
            }
        }
    }

    /// Close to the tree, the cloud behind its crown would look out over the date like a pair of ears. It hangs over the
    /// house there.
    static func place(ofCloud index: Int, seeded: CGPoint, in scene: BookScene) -> CGPoint {
        scene == .tree && index == 2 ? CGPoint(x: 282, y: 208) : seeded
    }

    /// Four clouds are always there. Each of the rest keeps one place, and comes in there as the sky fills.
    static func cloudStrength(_ index: Int, at cloud: Double) -> Double {
        index < 4 ? 1 : BookLight.eased(cloud * 5 - Double(index - 4))
    }

    /// One mass with a flat, thinning foot, lit from above: the puffs share one outline and one shading, and each
    /// only adds light to its own upper left.
    private static func drawCloud(
        in cg: CGContext, at center: CGPoint, scale: CGFloat, index: Int, top: BookTint, low: BookTint, opacity: Double, moon: CGPoint?
    ) {
        let puffs = clouds[index % clouds.count]
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: center.x, y: center.y)
        cg.scaleBy(x: index.isMultiple(of: 2) ? scale : -scale, y: scale * 0.62)
        cg.setAlpha(opacity)
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { cg.endTransparencyLayer() }
        cg.saveGState()
        for puff in puffs { cg.addEllipse(in: puff.frame) }
        cg.clip()
        if let shading = CGGradient.book([(top, 1), (top.mixed(with: low, 0.45), 1), (low, 1)], at: [0, 0.5, 1]) {
            cg.drawLinearGradient(
                shading, start: CGPoint(x: 0, y: -24), end: CGPoint(x: 0, y: 12),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        for puff in puffs.sorted(by: { $0.y < $1.y }) {
            cg.drawBookGradient(
                [(top, 0.95), (top, 0.35), (top, 0)], at: [0, 0.6, 1],
                from: CGPoint(x: puff.x - puff.radius * 0.35, y: puff.y - puff.radius * 0.6), puff.radius * 0.05,
                to: CGPoint(x: puff.x - puff.radius * 0.1, y: puff.y - puff.radius * 0.1), puff.radius
            )
        }
        cg.restoreGState()
        if let moon {
            // Before the moon it is a mist that the moon shines through, and it closes again a way off. So no edge of
            // either cuts the other.
            cg.saveGState()
            cg.scaleBy(x: index.isMultiple(of: 2) ? 1 / scale : -1 / scale, y: 1 / (scale * 0.62))
            cg.translateBy(x: -center.x, y: -center.y)
            cg.setBlendMode(.destinationOut)
            cg.drawBookGradient([(top, 0.72), (top, 0.66), (top, 0)], at: [0, 0.5, 1], from: moon, 0, to: moon, 54)
            cg.restoreGState()
        }
        // The foot thins out, so that a cloud rests on nothing.
        cg.setBlendMode(.destinationIn)
        if let foot = CGGradient.book([(top, 1), (top, 0.75), (top, 0)], at: [0, 0.4, 1]) {
            cg.drawLinearGradient(
                foot, start: CGPoint(x: 0, y: -1), end: CGPoint(x: 0, y: 13), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
    }

    /// Overcast: a low ceiling of long soft rolls, darker underneath.
    private func drawCeiling(in context: GraphicsContext, strength: Double, top: BookTint, low: BookTint) {
        for roll in 0..<6 {
            let foot = Double(30 + roll * 36)
            var random = BookRandom(seed: UInt32(60 + roll))
            let edge = (0...14).map { step in
                CGPoint(
                    x: Double(step) * 33 - 30,
                    y: foot + sin(Double(step) * 0.9 + Double(roll) * 1.7) * 7 + (random.next() - 0.5) * 13
                )
            }
            var body = Path.throughMidpoints([CGPoint(x: -40, y: foot)] + edge + [CGPoint(x: 450, y: foot)])
            body.addLine(to: CGPoint(x: 450, y: -40))
            body.addLine(to: CGPoint(x: -40, y: -40))
            body.closeSubpath()
            var fill = context
            fill.opacity = strength * (0.92 - Double(roll) * 0.09)
            fill.fill(body, with: .linearGradient(
                Gradient(colors: [top.color(0), top.mixed(with: low, 0.35).color(0.75), low.color(0.95)]),
                startPoint: CGPoint(x: 0, y: foot - 46), endPoint: CGPoint(x: 0, y: foot + 14)
            ))
        }
    }

    // MARK: What the prototype painted with

    private static let night = [BookTint(23, 26, 66), BookTint(37, 42, 98), BookTint(70, 64, 127), BookTint(106, 85, 144)]
    private static let day = [BookTint(121, 182, 230), BookTint(168, 212, 240), BookTint(214, 236, 243), BookTint(248, 240, 220)]
    private static let gold = [BookTint(74, 85, 156), BookTint(160, 122, 174), BookTint(240, 160, 136), BookTint(255, 208, 148)]
    private static let grayNight = [BookTint(30, 34, 64), BookTint(44, 49, 84), BookTint(61, 65, 104), BookTint(80, 82, 122)]
    private static let grayDay = [BookTint(147, 161, 180), BookTint(174, 185, 198), BookTint(198, 206, 214), BookTint(218, 221, 221)]

    private struct Puff {
        let x, y, radius: CGFloat
        var frame: CGRect { CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2) }
        init(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
            (self.x, self.y, self.radius) = (x, y, radius)
        }
    }

    private static let clouds: [[Puff]] = [
        [Puff(0, 0, 17), Puff(-20, 3, 12), Puff(18, 2, 14), Puff(-34, 7, 8), Puff(34, 6, 9), Puff(-9, -10, 13), Puff(9, -8, 12), Puff(26, -3, 9)],
        [Puff(0, 0, 14), Puff(-16, 2, 11), Puff(17, -3, 13), Puff(32, 4, 9), Puff(-30, 6, 8), Puff(5, -9, 11), Puff(45, 8, 6)],
        [Puff(0, 0, 19), Puff(-22, -2, 14), Puff(-40, 5, 10), Puff(21, 3, 13), Puff(37, 7, 8), Puff(-12, -12, 13), Puff(7, -13, 12), Puff(-52, 9, 6)],
    ]
}

/// A paint color of the book's world, 0...255 a channel. The world is a picture, not interface, so its
/// colors are its own and never tokens.
struct BookTint: Equatable {
    var red, green, blue: Double

    init(_ red: Double, _ green: Double, _ blue: Double) {
        (self.red, self.green, self.blue) = (red, green, blue)
    }

    /// The same color seen by moonlight.
    var moonlit: BookTint { BookTint(red * 0.36 + 10, green * 0.34 + 8, blue * 0.54 + 24) }

    /// Snow by moonlight, as `snowlit` in `scripts/book-art/world.js` has it: toward the blue of the ground at night.
    var snowlit: BookTint {
        let bright = red * 0.3 + green * 0.59 + blue * 0.11
        return moonlit.mixed(with: BookTint(bright * 0.31 + 14, bright * 0.385 + 14, bright * 0.6 + 28), 0.72)
    }

    func mixed(with other: BookTint, _ amount: Double) -> BookTint {
        BookTint(
            red + (other.red - red) * amount, green + (other.green - green) * amount, blue + (other.blue - blue) * amount
        )
    }

    func color(_ opacity: Double = 1) -> Color {
        Color(.sRGB, red: red / 255, green: green / 255, blue: blue / 255, opacity: opacity)
    }
}

/// The prototype's seeded random numbers, so every star and cloud lands where it did there.
struct BookRandom {
    private var state: UInt32

    init(seed: UInt32) { state = seed }

    /// The next number in 0..<1.
    mutating func next() -> Double {
        state &+= 0x6D2B_79F5
        var t = (state ^ (state >> 15)) &* (1 | state)
        t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
        return Double(t ^ (t >> 14)) / 4_294_967_296
    }
}

extension GraphicsContext {
    /// Soft light around a point, gone at `radius`.
    func fillGlow(at center: CGPoint, radius: CGFloat, _ tint: BookTint, _ strength: Double) {
        fill(
            Path(CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
            with: .radialGradient(
                Gradient(colors: [0.62, 0.22, 0.06, 0].map { tint.color($0 * strength) }),
                center: center, startRadius: 0, endRadius: radius
            )
        )
    }

    func fillOval(at center: CGPoint, radii: CGSize, _ tint: BookTint, _ opacity: Double = 1) {
        fill(
            Path(ellipseIn: CGRect(
                x: center.x - radii.width, y: center.y - radii.height, width: radii.width * 2, height: radii.height * 2
            )),
            with: .color(tint.color(opacity))
        )
    }
}

extension Path {
    /// A smooth line that starts and ends on the outer points and bends toward the ones between.
    static func throughMidpoints(_ points: [CGPoint]) -> Path {
        Path { path in
            path.move(to: points[0])
            for (point, next) in zip(points.dropFirst(), points.dropFirst(2)) {
                path.addQuadCurve(to: CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2), control: point)
            }
            path.addLine(to: points[points.count - 1])
        }
    }
}

private extension CGGradient {
    static func book(_ stops: [(tint: BookTint, opacity: Double)], at locations: [CGFloat]) -> CGGradient? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let components = stops.flatMap { [$0.tint.red / 255, $0.tint.green / 255, $0.tint.blue / 255, $0.opacity].map { CGFloat($0) } }
        return CGGradient(colorSpace: space, colorComponents: components, locations: locations, count: stops.count)
    }
}

private extension CGContext {
    /// A radial gradient between two circles that need not share a center, which SwiftUI's cannot do.
    func drawBookGradient(
        _ stops: [(tint: BookTint, opacity: Double)], at locations: [CGFloat],
        from start: CGPoint, _ startRadius: CGFloat, to end: CGPoint, _ endRadius: CGFloat
    ) {
        guard let gradient = CGGradient.book(stops, at: locations) else { return }
        drawRadialGradient(
            gradient, startCenter: start, startRadius: startRadius, endCenter: end, endRadius: endRadius,
            options: .drawsBeforeStartLocation
        )
    }
}
