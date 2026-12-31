import SwiftUI

/// One scene of the book's world, live: the sky, the land in its season, the lanterns and the air.
/// It fills its width at `BookArt.size`'s shape. Nothing redraws at rest, and changes are never animated,
/// so the page around it can switch its colors on `light.isDay` in the same frame.
///
/// Set `isStirring` while the page is touched: rain, snow and leaves move, then settle after it turns false.
/// To have the land there from the first frame, hold `BookArt.pictures(scene, land)` before showing this.
struct BookWorldView: View {
    let scene: BookScene
    let land: BookLand
    let light: BookLight
    let air: BookAir
    let lanterns: Int
    /// The last of `lanterns` is today's, which hangs larger and glows further.
    var isTodayLit = false
    /// The two of them left something here today (`BookTraces`).
    var hasTraces = false
    let isStirring: Bool
    /// The picture in one sentence, for VoiceOver.
    var spoken = ""

    @Environment(\.bookArrival) private var arrival

    /// Holding them here is what keeps them in memory.
    @State private var loaded: Loaded?

    /// Pictures that finished loading, and the place they show.
    struct Loaded {
        let scene: BookScene
        let land: BookLand
        let pictures: BookPictures
    }

    /// The page's entrance, when it is drawn here. The light's is `BookVeil`, and her room has its own.
    private var entrance: BookEntrance {
        let entrance = arrival.page.flatMap(BookEntrance.init(of:))
        return entrance == .mobile ? .daylight : entrance ?? .daylight
    }

    var body: some View {
        ZStack {
            BookArriving(entrance: entrance) { share in
                still(.ground, share: entrance == .sun ? share : 1)
                still(.marks, share: [.lanterns, .footprints, .todaysLantern].contains(entrance) ? share : 1)
            }
            BookAirView(land: land, isDay: light.isDay, air: air, isStirring: isStirring)
        }
        .aspectRatio(BookArt.size, contentMode: .fit)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(spoken.isEmpty)
        .task(id: [scene.rawValue, land.rawValue]) {
            guard let pictures = await BookArt.pictures(scene, land), !Task.isCancelled else { return }
            loaded = Loaded(scene: scene, land: land, pictures: pictures)
        }
    }

    /// Only the part that arrives gets its `share`, so the other isn't drawn again.
    private func still(_ part: BookStillView.Part, share: Double) -> some View {
        BookStillView(
            part: part, scene: scene, land: land, light: light, air: air, lanterns: lanterns, isTodayLit: isTodayLit,
            hasTraces: hasTraces, pictures: Self.pictures(for: scene, land, held: BookArt.heldPictures(scene, land), loaded: loaded),
            entrance: entrance, share: share
        )
        .equatable()
    }

    /// What to draw now. While a new season loads, the old one may stay, because the house and tree stand
    /// in the same place. Another scene's picture never does: its sky, lanterns and windows would not line up.
    static func pictures(for scene: BookScene, _ land: BookLand, held: BookPictures?, loaded: Loaded?) -> BookPictures? {
        guard let loaded, loaded.scene == scene else { return held }
        return loaded.land == land ? loaded.pictures : held ?? loaded.pictures
    }

    /// How far a lantern's light reaches in the whole scene's points: less on a full tree, and most for today's.
    static func lanternGlowRadius(count: Int, isTodays: Bool = false) -> CGFloat {
        isTodays ? 34 : count > 60 ? 12 : 15
    }

}

/// Everything but the falling air. It redraws only when one of its values changes.
private struct BookStillView: View, Equatable {
    enum Part {
        /// The sky, the land and the light on it.
        case ground
        /// What stands on it: footprints or boots, the lanterns, fireflies, and the fog over them.
        case marks
    }

    let part: Part
    let scene: BookScene
    let land: BookLand
    let light: BookLight
    let air: BookAir
    let lanterns: Int
    let isTodayLit: Bool
    let hasTraces: Bool
    let pictures: BookPictures?
    let entrance: BookEntrance
    /// How much of the entrance has been.
    let share: Double

    static func == (a: Self, b: Self) -> Bool {
        a.part == b.part && a.scene == b.scene && a.land == b.land && a.light == b.light && a.air == b.air
            && a.lanterns == b.lanterns && a.isTodayLit == b.isTodayLit && a.hasTraces == b.hasTraces
            && a.pictures === b.pictures && a.entrance == b.entrance && a.share == b.share
    }

    var body: some View {
        Canvas(opaque: part == .ground) { context, size in
            context.scaleBy(x: size.width / BookArt.size.width, y: size.width / BookArt.size.width)
            // The whole scene's points, seen through this scene's camera.
            let camera = BookArt.spots(in: scene)
            var world = context
            world.scaleBy(x: camera.zoom, y: camera.zoom)
            world.translateBy(x: -camera.origin.x, y: -camera.origin.y)
            switch part {
            case .ground: drawGround(in: context, world)
            case .marks: drawMarks(in: context, world)
            }
        }
    }

    private var dark: Double { 1 - light.day }
    private let everywhere = CGRect(x: -20, y: -20, width: 440, height: 660)

    private func drawGround(in context: GraphicsContext, _ world: GraphicsContext) {
        let sky = BookSky(light: light, air: air)
        sky.drawColors(in: context)
        sky.drawContents(in: world, scene: scene, sun: entrance == .sun ? BookLight.eased(share) : 1)
        drawLand(in: context)
        drawLowSun(in: world)
        if scene != .yard { drawHouseGlow(in: world) }
        if air.rain > 0.2 { drawPuddles(in: world, reflecting: sky.colors[2]) }
        if air.cloud > 0.4 { drawCloudShade(in: world) }
        sky.drawLightning(in: world)
    }

    private func drawMarks(in context: GraphicsContext, _ world: GraphicsContext) {
        if hasTraces { BookTraces(on: land).draw(in: world, isDark: dark > 0.5, share: entrance == .footprints ? share : 1) }
        drawLanterns(in: world)
        if land == .summer, dark > 0.6, air.rain == 0 { drawFireflies(in: world) }
        if air.fog > 0 { drawFog(in: context) }
    }

    private func drawLand(in context: GraphicsContext) {
        guard let pictures else { return }
        let frame = CGRect(origin: .zero, size: BookArt.size)
        context.draw(Image(uiImage: pictures.night), in: frame)
        var day = context
        day.opacity = light.day
        day.draw(Image(uiImage: pictures.day), in: frame)
    }

    private func drawLowSun(in context: GraphicsContext) {
        guard light.gold > 0.1 else { return }
        var context = context
        context.blendMode = .softLight
        let tint = BookTint(255, 170, 110)
        context.fill(Path(CGRect(x: -20, y: 180, width: 440, height: 500)), with: .linearGradient(
            Gradient(colors: [tint.color(0), tint.color(light.gold * 0.5 * (1 - air.cloud * 0.6))]),
            startPoint: CGPoint(x: 0, y: 180), endPoint: CGPoint(x: 0, y: 350)
        ))
    }

    /// The panes are already lit in the night picture. This is only the light around them.
    private func drawHouseGlow(in context: GraphicsContext) {
        guard dark > 0.25 else { return }
        var context = context
        context.blendMode = .screen
        let glows = BookArt.spots(in: .wide).glows
        for (index, glow) in glows.enumerated() {
            let isDoorLamp = index == glows.count - 1
            context.fillGlow(
                at: glow.center, radius: glow.radius,
                isDoorLamp ? BookTint(255, 200, 120) : BookTint(255, 176, 92), min(1, dark * 1.15) * 0.75
            )
        }
    }

    /// Water in the hollows: an uneven edge, the bank's shade along the top, and the sky in the rest.
    private func drawPuddles(in context: GraphicsContext, reflecting sky: BookTint) {
        let white = BookTint(255, 255, 255), bank = BookTint(58, 62, 78)
        for (x, y, width) in [(220.0, 457.0, 7.5), (249, 505, 10.5), (150, 440, 21), (318, 450, 25)] {
            func pool(_ share: Double, dropping: Double) -> Path {
                var edge = Path()
                edge.addLines((0..<48).map { step in
                    let angle = Double(step) / 48 * 2 * .pi
                    let reach = width * share * (1 + 0.12 * sin(angle * 2 + x) + 0.08 * sin(angle * 3 + y))
                    return CGPoint(x: x + cos(angle) * reach, y: y + sin(angle) * reach * 0.2 + dropping)
                })
                edge.closeSubpath()
                return edge
            }
            context.fill(pool(1.05, dropping: -0.4), with: .color(bank.color(air.rain * 0.4)))
            context.fill(pool(1, dropping: 0.4), with: .linearGradient(
                Gradient(colors: [sky.mixed(with: bank, 0.35).color(air.rain * 0.95), sky.mixed(with: white, 0.45).color(air.rain * 0.95)]),
                startPoint: CGPoint(x: x, y: y - width * 0.2), endPoint: CGPoint(x: x, y: y + width * 0.2)
            ))
            context.fillOval(at: CGPoint(x: x - width * 0.3, y: y + width * 0.05), radii: CGSize(width: width * 0.32, height: width * 0.022), white, air.rain * 0.7)
        }
    }

    private func drawCloudShade(in context: GraphicsContext) {
        var context = context
        context.blendMode = .multiply
        let strength = (air.cloud - 0.4) * (0.38 + air.storm * 0.55)
        context.fill(Path(everywhere), with: .color(BookTint(120, 132, 166).color(strength)))
    }

    /// Past 60 they are smaller, and only every fourth one glows, so a full tree stays a tree. Today's is last.
    private func drawLanterns(in context: GraphicsContext) {
        let spots = BookArt.lanternSpots.prefix(max(0, lanterns)), small = lanterns > 60, unlit = BookTint(110, 78, 56)
        if entrance == .todaysLantern, isTodayLit, let spot = spots.last {
            context.fillGlow(
                at: CGPoint(x: spot.x, y: spot.y + 8), radius: 84, BookTint(255, 184, 84), (1.45 - dark * 0.85) * BookEntrance.flare(share)
            )
        }
        for (index, spot) in spots.enumerated() {
            let isTodays = isTodayLit && index == spots.count - 1
            let size = isTodays ? 1.7 : small ? 0.62 : 1, lit = lit(index, of: spots.count, isTodays: isTodays)
            if isTodays || !small || index.isMultiple(of: 4) {
                context.fillGlow(
                    at: CGPoint(x: spot.x, y: spot.y + 4),
                    radius: BookWorldView.lanternGlowRadius(count: lanterns, isTodays: isTodays),
                    BookTint(255, 196, 110), (0.3 + dark * 0.7) * lit
                )
            }
            var string = Path()
            string.move(to: spot)
            string.addLine(to: CGPoint(x: spot.x, y: spot.y + 2.4 * size))
            context.stroke(string, with: .color(BookTint(74, 55, 45).color()), lineWidth: 0.7)
            let body = CGPoint(x: spot.x, y: spot.y + 5 * size)
            context.fillOval(at: body, radii: CGSize(width: 2.3 * size, height: 2.8 * size), unlit.mixed(with: BookTint(226, 139, 62), lit))
            context.fillOval(at: body, radii: CGSize(width: 1.7 * size, height: 2.3 * size), BookTint(141, 104, 74).mixed(with: BookTint(255, 227, 160), lit))
        }
    }

    /// How brightly a lantern burns while its page arrives.
    private func lit(_ index: Int, of count: Int, isTodays: Bool) -> Double {
        switch entrance {
        case .lanterns: BookEntrance.lit(lantern: index, of: count, at: share)
        case .todaysLantern: isTodays ? BookEntrance.todaysLit(share) : 1
        default: 1
        }
    }

    private func drawFireflies(in context: GraphicsContext) {
        var random = BookRandom(seed: 9)
        for _ in 0..<30 {
            let center = CGPoint(x: random.next() * BookArt.size.width, y: 380 + random.next() * 130)
            context.fillGlow(at: center, radius: 9, BookTint(226, 255, 140), 0.9)
            context.fillOval(at: center, radii: CGSize(width: 1.3, height: 1.3), BookTint(244, 255, 194))
        }
    }

    private func drawFog(in context: GraphicsContext) {
        let bank = BookTint(104, 104, 152).mixed(with: BookTint(240, 242, 244), light.day)
        for (y, strength) in [(300.0, 0.7), (370, 0.85), (440, 0.8)] {
            context.fill(Path(CGRect(x: 0, y: y - 80, width: BookArt.size.width, height: 160)), with: .linearGradient(
                Gradient(colors: [bank.color(0), bank.color(air.fog * strength), bank.color(0)]),
                startPoint: CGPoint(x: 0, y: y - 80), endPoint: CGPoint(x: 0, y: y + 80)
            ))
        }
        let veil = BookTint(104, 104, 152).mixed(with: BookTint(236, 239, 243), light.day)
        context.fill(Path(everywhere), with: .color(veil.color(air.fog * 0.25)))
    }
}
