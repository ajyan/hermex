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

    /// Holding them here is what keeps them in memory.
    @State private var loaded: Loaded?

    /// Pictures that finished loading, and the place they show.
    struct Loaded {
        let scene: BookScene
        let land: BookLand
        let pictures: BookPictures
    }

    var body: some View {
        ZStack {
            BookStillView(
                scene: scene, land: land, light: light, air: air, lanterns: lanterns, isTodayLit: isTodayLit,
                hasTraces: hasTraces, pictures: Self.pictures(for: scene, land, held: BookArt.heldPictures(scene, land), loaded: loaded)
            )
            .equatable()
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
    let scene: BookScene
    let land: BookLand
    let light: BookLight
    let air: BookAir
    let lanterns: Int
    let isTodayLit: Bool
    let hasTraces: Bool
    let pictures: BookPictures?

    static func == (a: Self, b: Self) -> Bool {
        a.scene == b.scene && a.land == b.land && a.light == b.light && a.air == b.air
            && a.lanterns == b.lanterns && a.isTodayLit == b.isTodayLit && a.hasTraces == b.hasTraces
            && a.pictures === b.pictures
    }

    var body: some View {
        Canvas(opaque: true) { context, size in
            context.scaleBy(x: size.width / BookArt.size.width, y: size.width / BookArt.size.width)
            draw(in: context)
        }
    }

    private var dark: Double { 1 - light.day }
    private let everywhere = CGRect(x: -20, y: -20, width: 440, height: 660)

    private func draw(in context: GraphicsContext) {
        let camera = BookArt.spots(in: scene)
        // The whole scene's points, seen through this scene's camera.
        var world = context
        world.scaleBy(x: camera.zoom, y: camera.zoom)
        world.translateBy(x: -camera.origin.x, y: -camera.origin.y)

        let sky = BookSky(light: light, air: air)
        sky.drawColors(in: context)
        sky.drawContents(in: world, scene: scene)
        drawLand(in: context)
        drawLowSun(in: world)
        if scene != .yard { drawHouseGlow(in: world) }
        if air.rain > 0.2 { drawPuddles(in: world, reflecting: sky.colors[2]) }
        if air.cloud > 0.4 { drawCloudShade(in: world) }
        if hasTraces { BookTraces(on: land).draw(in: world, isDark: dark > 0.5) }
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

    private func drawPuddles(in context: GraphicsContext, reflecting sky: BookTint) {
        let water = sky.mixed(with: BookTint(255, 255, 255), 0.12)
        for (x, y, width) in [(214.0, 452.0, 26.0), (252, 486, 34), (150, 440, 22), (312, 448, 28)] {
            context.fillOval(at: CGPoint(x: x, y: y), radii: CGSize(width: width, height: width * 0.17), water, air.rain * 0.75)
            var shine = Path()
            shine.move(to: CGPoint(x: x - width * 0.5, y: y))
            shine.addLine(to: CGPoint(x: x + width * 0.2, y: y))
            context.stroke(shine, with: .color(BookTint(255, 255, 255).color(air.rain * 0.5)), lineWidth: 0.9)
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
        let spots = BookArt.lanternSpots.prefix(max(0, lanterns)), small = lanterns > 60
        for (index, spot) in spots.enumerated() {
            let isTodays = isTodayLit && index == spots.count - 1
            let size = isTodays ? 1.7 : small ? 0.62 : 1
            if isTodays || !small || index.isMultiple(of: 4) {
                context.fillGlow(
                    at: CGPoint(x: spot.x, y: spot.y + 4),
                    radius: BookWorldView.lanternGlowRadius(count: lanterns, isTodays: isTodays),
                    BookTint(255, 196, 110), 0.3 + dark * 0.7
                )
            }
            var string = Path()
            string.move(to: spot)
            string.addLine(to: CGPoint(x: spot.x, y: spot.y + 2.4 * size))
            context.stroke(string, with: .color(BookTint(74, 55, 45).color()), lineWidth: 0.7)
            let body = CGPoint(x: spot.x, y: spot.y + 5 * size)
            context.fillOval(at: body, radii: CGSize(width: 2.3 * size, height: 2.8 * size), BookTint(226, 139, 62))
            context.fillOval(at: body, radii: CGSize(width: 1.7 * size, height: 2.3 * size), BookTint(255, 227, 160))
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
