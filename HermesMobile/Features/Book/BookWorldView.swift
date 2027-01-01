import SwiftUI

/// One scene of the book's world, live: the sky, the land in its season, the lanterns and the air.
/// It fills its width at `BookArt.size`'s shape. Nothing redraws at rest, and changes are never animated,
/// so the page around it can switch its colors on `light.isDay` in the same frame.
///
/// Set `isStirring` while the page is touched: rain, snow and leaves move, then settle after it turns false.
/// Nothing of it shows before its pictures are held and the weather is known (`BookOutlook`). Then the finished scene fades
/// in, and so does a later forecast over an earlier one. As the book opens it is simply there, under the page's own light
/// coming up. To have it there from the first frame, hold `BookArt.pictures(scene, land)` before showing this.
struct BookWorldView: View {
    let scene: BookScene
    /// How far down the page the land stands (`BookFraming`).
    var lift: CGFloat = 0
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
    @Environment(\.bookOutlook) private var outlook
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bookTouch) private var touch
    @State private var order = Order()

    /// Holding them here is what keeps them in memory.
    @State private var loaded: Loaded?

    /// The first snow over a land without any (`BookDusting`), held while some falls. Nil inside when it couldn't be had:
    /// the scene then shows without.
    @State private var dusting: Dusting?

    private struct Dusting {
        let scene: BookScene
        let picture: UIImage?
    }

    /// What a load is for. A failed one is tried again when he comes back to the app.
    private struct Needed: Hashable {
        let scene: BookScene
        var land: BookLand?
        var halves = BookHalves.both
        let isHere: Bool
    }

    private var halves: BookHalves { BookHalves(day: light.day) }

    private var isDusted: Bool { land != .winterSnow && air.snow > 0 }
    private var dusted: UIImage? { BookArt.heldDusting(on: scene) ?? (dusting?.scene == scene ? dusting?.picture : nil) }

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

    /// One finished scene: its pictures under one forecast.
    private struct Scene: Hashable {
        let pictures: ObjectIdentifier
        let forecast: Date?
    }

    /// Lays each new scene over the one before it, which stays until it is covered.
    private final class Order {
        private var scenes: [Scene: Double] = [:]
        var isEmpty: Bool { scenes.isEmpty }
        func has(_ scene: Scene) -> Bool { scenes[scene] != nil }

        func place(of scene: Scene) -> Double {
            if scenes[scene] == nil { scenes[scene] = Double(scenes.count) }
            return scenes[scene] ?? 0
        }
    }

    var body: some View {
        let pictures = Self.pictures(for: scene, land, held: BookArt.heldPictures(scene, land, halves), loaded: loaded)
        let finished = outlook.isKnown ? pictures.map { Scene(pictures: ObjectIdentifier($0), forecast: outlook.forecast) } : nil
        // A scene that opens in the snow waits for what lies. One that is there already stays, and its snow comes in from none.
        let shown = finished.flatMap { !isDusted || dusted != nil || dusting?.scene == scene || order.has($0) ? $0 : nil }
        let isFirst = order.isEmpty
        ZStack {
            if let shown, let pictures {
                whole(pictures)
                    .id(shown)
                    .transition(.asymmetric(insertion: .opacity, removal: HXMotion.coveredTransition))
                    .zIndex(order.place(of: shown))
            }
        }
        .animation(isFirst && arrival.isOpening ? nil : HXMotion.panel(reduceMotion: arrival.reduceMotion), value: shown)
        .aspectRatio(BookArt.size, contentMode: .fit)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(spoken.isEmpty)
        .task(id: Needed(
            scene: scene, land: land, halves: halves, isHere: scenePhase == .active || loaded?.scene == scene && loaded?.land == land
        )) {
            guard let pictures = await BookArt.pictures(scene, land, halves), !Task.isCancelled else { return }
            loaded = Loaded(scene: scene, land: land, pictures: pictures)
        }
        .task(id: isDusted ? Needed(scene: scene, isHere: scenePhase == .active || dusted != nil) : nil) {
            guard isDusted else { return }
            let picture = await BookArt.dusting(on: scene)
            guard !Task.isCancelled else { return }
            dusting = Dusting(scene: scene, picture: picture)
        }
    }

    private func whole(_ pictures: BookPictures) -> some View {
        ZStack {
            BookArriving(entrance: entrance) { share in
                still(.ground, pictures, share: entrance == .sun ? share : 1)
            }
            if isDusted, let dusted { BookDusting(scene: scene, lift: lift, light: light, air: air, picture: dusted) }
            if air.storm > 0.5 {
                BookLanding { share in
                    BookStirred(scene: scene, lift: lift) { BookSky.drawLightning(in: $0, strength: BookSky.lightning(storm: air.storm, at: share)) }
                }
            }
            BookArriving(entrance: entrance) { share in
                still(.marks, pictures, share: [.lanterns, .footprints, .todaysLantern].contains(entrance) ? share : 1)
            }
            if land == .summer, light.day < 0.4, air.calm > 0 {
                BookLanding { share in
                    BookStirred(scene: scene, lift: lift) { BookFireflies.draw(in: $0, isFar: scene == .far, calm: air.calm, share: share) }
                }
            }
            BookAirView(land: land, isDay: light.isDay, air: air, isStirring: isStirring, disc: scene == .wide || scene == .yard ? light.sunOrMoon : nil)
            BookVeil()
        }
    }

    /// Only the part that arrives gets its `share`, so the other isn't drawn again.
    private func still(_ part: BookStillView.Part, _ pictures: BookPictures, share: Double) -> some View {
        BookStillView(
            part: part, scene: scene, lift: lift, land: land, light: light, air: air, lanterns: lanterns, isTodayLit: isTodayLit,
            hasTraces: hasTraces, day: pictures.day, night: pictures.night,
            entrance: entrance, share: share, drew: { [touch, page = arrival.page] in if let page { touch?.drawn.insert(page) } }
        )
        .equatable()
    }

    /// What to draw now. While a new season loads, the old one may stay, because the house and tree stand
    /// in the same place. Another scene's picture never does: its sky, lanterns and windows would not line up.
    static func pictures(for scene: BookScene, _ land: BookLand, held: BookPictures?, loaded: Loaded?) -> BookPictures? {
        guard let loaded, loaded.scene == scene else { return held }
        return loaded.land == land ? loaded.pictures : held ?? loaded.pictures
    }
}

/// Everything but the falling air. It redraws only when one of its values changes.
private struct BookStillView: View, Equatable {
    enum Part {
        /// The sky, the land and the light on it.
        case ground
        /// What stands on it: footprints or boots, the lanterns, and the fog over them.
        case marks
    }

    let part: Part
    let scene: BookScene
    let lift: CGFloat
    let land: BookLand
    let light: BookLight
    let air: BookAir
    let lanterns: Int
    let isTodayLit: Bool
    let hasTraces: Bool
    /// The land painted by day and by night. The one that the hour doesn't need may still be on its way.
    let day, night: UIImage?
    let entrance: BookEntrance
    /// How much of the entrance has been.
    let share: Double
    /// Told each time it has been drawn. It is not compared.
    let drew: () -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.part == b.part && a.scene == b.scene && a.lift == b.lift && a.land == b.land && a.light == b.light && a.air == b.air
            && a.lanterns == b.lanterns && a.isTodayLit == b.isTodayLit && a.hasTraces == b.hasTraces
            && a.day === b.day && a.night === b.night && a.entrance == b.entrance && a.share == b.share
    }

    var body: some View {
        Canvas(opaque: part == .ground) { context, size in
            let (page, world) = context.look(at: scene, lift: lift, width: size.width)
            switch part {
            case .ground:
                drawGround(in: context, page, world)
                drew()
            case .marks: drawMarks(in: context, page, world)
            }
        }
    }

    private var dark: Double { 1 - light.day }
    private let everywhere = CGRect(x: -450, y: -400, width: 900, height: 1900)

    private func drawGround(in context: GraphicsContext, _ page: GraphicsContext, _ world: GraphicsContext) {
        let sky = BookSky(light: light, air: air)
        sky.drawColors(in: context)
        // From far back the sky is as wide as the page, not as the world.
        sky.drawContents(in: scene == .far ? context : world, scene: scene, sun: entrance == .sun ? BookLight.eased(share) : 1)
        drawLand(in: page)
        if scene == .wide || scene == .yard { drawSunThrough(in: world) }
        drawLowSun(in: world)
        if scene != .yard { drawHouseGlow(in: world) }
        if air.rain > 0.2 { drawPuddles(in: world, reflecting: sky.colors[2]) }
        if air.cloud > 0.4 { drawCloudShade(in: world) }
    }

    private func drawMarks(in context: GraphicsContext, _ page: GraphicsContext, _ world: GraphicsContext) {
        if hasTraces { BookTraces(on: land).draw(in: world, isDark: dark > 0.5, share: entrance == .footprints ? share : 1) }
        drawLanterns(in: world)
        if air.fog > 0 {
            drawFog(in: world)
            if scene != .yard { drawWindowsThroughFog(in: world) }
            drawLanternsThroughFog(in: world)
        }
    }

    private func drawLand(in context: GraphicsContext) {
        let frame = CGRect(origin: .zero, size: BookArt.size)
        // Smoke and twigs are clear in part, and would show the one picture through the other. So a whole hour draws one,
        // and between them each adds its own share.
        guard light.day > 0, light.day < 1, let day, let night else {
            guard let picture = light.day > 0 ? day ?? night : night ?? day else { return }
            return context.draw(Image(uiImage: picture), in: frame)
        }
        context.drawLayer { layer in
            layer.opacity = 1 - light.day
            layer.draw(Image(uiImage: night), in: frame)
            layer.opacity = light.day
            layer.blendMode = .plusLighter
            layer.draw(Image(uiImage: day), in: frame)
        }
    }

    /// A low sun stands behind the tree or the house, and its light comes round them and through the leaves.
    private func drawSunThrough(in context: GraphicsContext) {
        let low = BookLight.eased((light.sunOrMoon.y - 145) / 60)
        guard light.isSunUp, low > 0, air.cloud < 0.9 else { return }
        var context = context
        context.blendMode = .screen
        let out = (entrance == .sun ? BookLight.eased(share) : 1) * low * (1 - air.cloud)
        context.fillGlow(at: light.sunOrMoon, radius: 96, BookTint(255, 206, 124).mixed(with: BookTint(255, 158, 88), light.gold), 0.9 * out)
    }

    private func drawLowSun(in context: GraphicsContext) {
        guard light.gold > 0.1 else { return }
        var context = context
        context.blendMode = .softLight
        let tint = BookTint(255, 170, 110)
        context.fill(Path(CGRect(x: -450, y: 180, width: 900, height: 1300)), with: .linearGradient(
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

    /// Water lying in the hollows of the grass, clear of the path: the sky in it, a soft uneven edge, and blades in front.
    private func drawPuddles(in context: GraphicsContext, reflecting sky: BookTint) {
        let white = BookTint(255, 255, 255)
        // After dark it is still sky, which is lighter than the ground about it.
        let blue = sky.mixed(with: BookTint(122, 164, 208), 0.45 * light.day).mixed(with: BookTint(132, 138, 196), 0.5 * dark)
        for (x, y, width, turn) in [(146.0, 443.0, 17.0, 0.4), (322, 456, 22, 2.9), (172, 504, 14, 4.6)] {
            func pool(_ share: Double) -> Path {
                Path.throughMidpoints((0...26).map { step in
                    let angle = Double(step % 24) / 24 * 2 * .pi
                    let reach = width * share * (1 + 0.09 * sin(angle * 2 + turn) + 0.08 * sin(angle * 3 + turn * 2) + 0.05 * sin(angle * 5 + turn))
                    // Blunt at the ends, so that it is a pool and not a leaf.
                    let depth = sin(angle) < 0 ? -pow(-sin(angle), 0.75) : pow(sin(angle), 0.75)
                    return CGPoint(x: x + cos(angle) * reach, y: y + depth * reach * 0.17)
                })
            }
            var water = context
            water.opacity = air.rain
            var damp = water
            damp.addFilter(.blur(radius: 1.4))
            damp.fill(pool(1.12), with: .color(BookTint(44, 56, 52).color(0.3)))
            water.fill(pool(1), with: .linearGradient(
                Gradient(colors: [blue.mixed(with: BookTint(52, 78, 104), 0.25 * light.day).color(0.9), blue.mixed(with: white, 0.25 * light.day).color(0.9)]),
                startPoint: CGPoint(x: x, y: y - width * 0.16), endPoint: CGPoint(x: x, y: y + width * 0.16)
            ))
            // A cloud lies in it, upside down.
            water.clip(to: pool(0.94))
            water.addFilter(.blur(radius: 0.7))
            for (side, reach) in [(-0.35, 0.34), (-0.05, 0.24)] {
                water.fillOval(at: CGPoint(x: x + width * side, y: y - width * 0.03), radii: CGSize(width: width * reach, height: width * 0.045), white, 0.45 - 0.3 * dark)
            }
            drawBlades(in: context, along: x, y + width * 0.15, width)
        }
    }

    /// A few blades of the land's grass along the near edge of a puddle.
    private func drawBlades(in context: GraphicsContext, along x: Double, _ y: Double, _ width: Double) {
        let day: [BookTint] = switch land {
        case .spring: [BookTint(95, 158, 90), BookTint(125, 181, 108)]
        case .summer: [BookTint(63, 124, 65), BookTint(92, 150, 80)]
        case .autumn: [BookTint(143, 107, 52), BookTint(181, 135, 63)]
        case .winterBare: [BookTint(108, 97, 89), BookTint(148, 129, 92)]
        case .winterSnow: []
        }
        guard !day.isEmpty else { return }
        var random = BookRandom(seed: UInt32(x))
        for index in 0..<11 {
            let foot = x + (random.next() - 0.5) * width * 1.7, height = 2.4 + random.next() * 2.4, lean = (random.next() - 0.5) * 2.6
            let base = y + 0.6 - pow((foot - x) / width, 2) * width * 0.13
            var blade = Path()
            blade.move(to: CGPoint(x: foot - 0.45, y: base))
            blade.addQuadCurve(to: CGPoint(x: foot + lean, y: base - height), control: CGPoint(x: foot - 0.2, y: base - height * 0.6))
            blade.addQuadCurve(to: CGPoint(x: foot + 0.45, y: base), control: CGPoint(x: foot + 0.5, y: base - height * 0.5))
            let tint = day[index % day.count]
            context.fill(blade, with: .color(tint.moonlit.mixed(with: tint, light.day).color(min(1, air.rain * 1.4))))
        }
    }

    private func drawCloudShade(in context: GraphicsContext) {
        var context = context
        context.blendMode = .multiply
        context.fill(Path(everywhere), with: .color(BookSky.cloudShade.color(BookSky.shade(of: air))))
    }

    /// The older ones first, so that today's hangs in front.
    private func drawLanterns(in context: GraphicsContext) {
        let spots = BookArt.lanternSpots, hung = BookLantern.hung(count: lanterns, isTodayLit: isTodayLit)
        if entrance == .todaysLantern, let today = hung.last, today.kind == .today, spots.indices.contains(today.spot) {
            let spot = spots[today.spot]
            context.fillGlow(
                at: CGPoint(x: spot.x, y: spot.y + 8), radius: 44 + 40 * dark, BookTint(255, 184, 84), 0.6 * BookEntrance.flare(share)
            )
        }
        guard !spots.isEmpty else { return }
        let hanging = hung.enumerated().map { index, lantern in
            (lantern, spots[lantern.spot % spots.count], lit(index, of: hung.count, isTodays: lantern.kind == .today))
        }
        for (lantern, spot, lit) in hanging { lantern.drawShade(in: context, from: spot, on: land, lit: lit, dark: dark) }
        for (lantern, spot, lit) in hanging { lantern.drawGlow(in: context, from: spot, lit: lit, dark: dark) }
        for (lantern, spot, lit) in hanging { lantern.draw(in: context, from: spot, on: land, lit: lit, dark: dark) }
    }

    /// Their light comes through the fog, each a soft ball with a bright heart.
    private func drawLanternsThroughFog(in context: GraphicsContext) {
        let spots = BookArt.lanternSpots, hung = BookLantern.hung(count: lanterns, isTodayLit: isTodayLit)
        guard !spots.isEmpty else { return }
        for (index, lantern) in hung.enumerated() {
            let spot = spots[lantern.spot % spots.count], lit = lit(index, of: hung.count, isTodays: lantern.kind == .today) * air.fog
            lantern.drawGlow(in: context, from: spot, lit: lit * 0.8, dark: dark)
            context.fillGlow(at: CGPoint(x: spot.x, y: spot.y + 5.2 * lantern.size), radius: 5.5 * lantern.size, BookTint(255, 236, 186), (0.5 + 0.8 * dark) * lit)
        }
    }

    /// So does the light in the house after dark: each pane a soft square of it, in a wider glow, and the lamp by the door.
    private func drawWindowsThroughFog(in context: GraphicsContext) {
        let lit = BookLight.eased((dark - 0.25) / 0.5) * air.fog, spots = BookArt.spots(in: .wide)
        guard lit > 0 else { return }
        for glow in spots.glows { context.fillGlow(at: glow.center, radius: glow.radius * 0.8, BookTint(255, 190, 108), 0.7 * lit) }
        if let lamp = spots.glows.last { context.fillGlow(at: lamp.center, radius: 7, BookTint(255, 236, 186), 1.2 * lit) }
        var panes = context
        panes.addFilter(.blur(radius: 1.6))
        for pane in spots.windows { panes.fill(Path(pane), with: .color(BookTint(255, 216, 146).color(0.6 * lit))) }
    }

    /// How brightly a lantern burns while its page arrives.
    private func lit(_ index: Int, of count: Int, isTodays: Bool) -> Double {
        switch entrance {
        case .lanterns: BookEntrance.lit(lantern: index, of: count, at: share)
        case .todaysLantern: isTodays ? BookEntrance.todaysLit(share) : 1
        default: 1
        }
    }

    /// Thickest about the far hills and thinner toward us, so that what is near stands out of it.
    private func drawFog(in context: GraphicsContext) {
        let bank = BookTint(112, 114, 166).mixed(with: BookTint(238, 241, 244), light.day)
        let stops = [(150.0, 0.1), (250, 0.4), (325, 0.92), (365, 0.78), (420, 0.46), (500, 0.2), (620, 0.1)]
        context.fill(Path(everywhere), with: .linearGradient(
            Gradient(stops: stops.map { y, strength in .init(color: bank.color(air.fog * strength), location: (y - 150) / 470) }),
            startPoint: CGPoint(x: 0, y: 150), endPoint: CGPoint(x: 0, y: 620)
        ))
    }
}

private extension GraphicsContext {
    /// Sets up the page's points, and gives the land's, `lift` further down, and the whole scene's as seen through the
    /// scene's own camera.
    mutating func look(at scene: BookScene, lift: CGFloat, width: CGFloat) -> (page: GraphicsContext, world: GraphicsContext) {
        scaleBy(x: width / BookArt.size.width, y: width / BookArt.size.width)
        let camera = BookArt.spots(in: scene)
        var page = self
        page.translateBy(x: 0, y: lift)
        var world = page
        world.scaleBy(x: camera.zoom, y: camera.zoom)
        world.translateBy(x: -camera.origin.x, y: -camera.origin.y)
        return (page, world)
    }
}

/// A part of the scene that stirs by itself as the page lands, drawn in the whole scene's points.
private struct BookStirred: View {
    let scene: BookScene
    let lift: CGFloat
    let draw: (GraphicsContext) -> Void

    var body: some View {
        Canvas { context, size in draw(context.look(at: scene, lift: lift, width: size.width).world) }
    }
}

/// Fireflies over the grass on a dry summer night. Each drifts round once, slowly, as the page lands, and ends where it was.
enum BookFireflies {
    /// How far one is from its place, and how brightly it glows.
    static func drift(turn: Double, at share: Double) -> (offset: CGSize, glow: Double) {
        let way = BookLight.eased(share) * 2 * .pi, side = turn < 0.5 ? 1.0 : -1
        let reach = 4 + turn * 5
        let blink = sin(way / 2) * sin(way / 2) * (0.5 + 0.5 * sin(turn * 40 + way))
        return (CGSize(width: side * sin(way) * reach, height: (cos(way) - 1) * reach * 0.5), 1 - 0.7 * blink)
    }

    static func draw(in context: GraphicsContext, isFar: Bool, calm: Double, share: Double) {
        var random = BookRandom(seed: 9), turns = BookRandom(seed: 41)
        let field = isFar ? -430.0...418 : 0...BookArt.size.width, depth: Double = isFar ? 560 : 130
        for _ in 0..<30 {
            let place = CGPoint(x: field.lowerBound + random.next() * (field.upperBound - field.lowerBound), y: 380 + random.next() * depth)
            let (offset, glow) = drift(turn: turns.next(), at: share)
            let center = CGPoint(x: place.x + offset.width, y: place.y + offset.height)
            context.fillGlow(at: center, radius: 9, BookTint(226, 255, 140), 0.9 * glow * calm)
            context.fillOval(at: center, radii: CGSize(width: 1.3, height: 1.3), BookTint(244, 255, 194), glow * calm)
        }
    }
}
