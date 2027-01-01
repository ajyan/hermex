import SwiftUI

/// Rain, snow, leaves and wind in front of the land. They move while `isStirring`, ease to a stop
/// after it or after the page has landed, and hang where they stopped. The wind's own lines go as it does.
/// Reduce Motion keeps them still.
struct BookAirView: View {
    let land: BookLand
    let isDay: Bool
    let air: BookAir
    let isStirring: Bool
    /// The sun or moon, where this scene shows one. Nothing drifts across it.
    var disc: CGPoint?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.bookArrival) private var arrival
    @State private var field = BookAirField()
    /// When the touch ended, until the air has settled.
    @State private var releasedAt: Date?

    var body: some View {
        let paused = Self.isPaused(
            isStirring: isStirring, isSettling: releasedAt != nil, reduceMotion: reduceMotion,
            hasAir: BookAirField.hasAir(air, over: land), isHeld: !arrival.isUp
        )
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: paused)) { timeline in
            Canvas { context, size in
                context.scaleBy(x: size.width / BookArt.size.width, y: size.width / BookArt.size.width)
                if !paused {
                    let pace = isStirring ? 1 : Self.pace(afterRelease: timeline.date.timeIntervalSince(releasedAt ?? timeline.date))
                    field.advance(to: timeline.date, pace: pace, air: air)
                }
                // A page that turns keeps its wind as it was.
                field.draw(in: context, air: air, land: land, isDay: isDay, wind: paused && arrival.isUp ? 0 : field.pace, disc: disc)
            }
        }
        .onChange(of: isStirring) { _, isStirring in
            releasedAt = isStirring ? nil : .now
        }
        .onChange(of: arrival.stirsAir, initial: true) {
            // One breath of it as the page lands.
            if arrival.stirsAir, !isStirring { releasedAt = .now + arrival.airHolds }
        }
        .task(id: releasedAt) {
            guard let releasedAt else { return }
            let left = releasedAt.timeIntervalSinceNow + Self.settleTime
            guard (try? await Task.sleep(for: .seconds(max(0, left)))) != nil else { return }
            self.releasedAt = nil
        }
    }

    /// Whether the timeline stands still, so nothing redraws. A page that turns holds its air, so that it is the same
    /// when it lies flat again.
    static func isPaused(isStirring: Bool, isSettling: Bool, reduceMotion: Bool, hasAir: Bool, isHeld: Bool = false) -> Bool {
        isHeld || reduceMotion || !hasAir || !(isStirring || isSettling)
    }

    /// How fast the air still moves, 1 at the moment of release. It loses 3.5% each 60th of a second.
    static func pace(afterRelease seconds: TimeInterval) -> Double {
        pow(0.965, max(0, seconds) * 60)
    }

    /// How long until the pace is down to 3%, too slow to see stop: about 1.6 s.
    static let settleTime: TimeInterval = log(0.03) / log(0.965) / 60
}

/// The drops, flakes and leaves, and where each one is now. One set serves every kind of air, so an hour
/// that turns rain to snow changes them in place.
final class BookAirField {
    struct Particle: Equatable {
        var x, y: Double
        /// How near it is, 0...1: nearer is larger and faster.
        let nearness: Double
        /// Its own turn, 0..<7, so no two sway or face alike.
        let turn: Double
    }

    private(set) var particles = BookAirField.start
    /// How fast it moved in the last frame, 0 to 1, and how far the wind has come.
    private(set) var pace = 0.0
    private var blown = 0.0
    private var random = BookRandom(seed: 71)
    private var lastFrame: Date?

    private static let start: [Particle] = {
        var random = BookRandom(seed: 5)
        return (0..<240).map { _ in
            Particle(
                x: random.next() * BookArt.size.width, y: random.next() * BookArt.size.height,
                nearness: random.next(), turn: random.next() * 7
            )
        }
    }()

    static func hasAir(_ air: BookAir, over land: BookLand) -> Bool {
        air.rain > 0 || air.snow > 0 || drift(air, over: land) > 0
    }

    /// How much is blowing about. Autumn always loses a few leaves in dry air.
    private static func drift(_ air: BookAir, over land: BookLand) -> Double {
        if air.wind > 0 { return air.wind }
        return land == .autumn && air.rain == 0 && air.snow == 0 ? 0.25 : 0
    }

    /// Moves everything by the time since the last frame. The first frame after a rest counts as one frame.
    func advance(to date: Date, pace: Double, air: BookAir) {
        let elapsed = lastFrame.map { date.timeIntervalSince($0) } ?? 0
        lastFrame = date
        self.pace = pace
        guard elapsed > 0 else { return }
        let frames = (elapsed > 0.1 ? 1 : elapsed * 60) * pace
        blown += 2.2 * frames
        let width = BookArt.size.width, height = BookArt.size.height
        for index in particles.indices {
            var particle = particles[index]
            if air.rain > 0 {
                let fall = (9 + particle.nearness * 9) * frames
                particle.y += fall
                particle.x -= fall * Self.rainSlant(air)
            } else if air.snow > 0 {
                particle.y += (0.5 + particle.nearness * 1.5) * frames
                particle.x += (sin(particle.y * 0.02 + particle.turn) * 0.4 - air.wind * 2) * frames
            } else {
                particle.y += (0.3 + particle.nearness * 0.6) * frames
                particle.x += (0.4 + air.wind * 4 + particle.nearness) * frames
            }
            if particle.y > height {
                particle.y = -12
                particle.x = random.next() * width
            }
            if particle.x < -12 { particle.x = width + 8 }
            if particle.x > width + 12 { particle.x = -8 }
            particles[index] = particle
        }
    }

    /// - Parameters:
    ///   - wind: how strongly the wind's lines show.
    ///   - disc: where the sun or moon is, if the scene shows it.
    func draw(in context: GraphicsContext, air: BookAir, land: BookLand, isDay: Bool, wind: Double = 0, disc: CGPoint? = nil) {
        if air.rain > 0 { drawRain(in: context, air: air, isDay: isDay) }
        if air.snow > 0 {
            drawSnow(in: context, air: air, disc: disc)
        } else {
            drawLeaves(in: context, air: air, land: land, isDay: isDay, disc: disc)
            drawGusts(in: context, strength: air.wind * wind)
        }
    }

    /// How strongly a particle shows when there are `count` of them: the last one comes and goes softly.
    static func presence(_ index: Int, of count: Double) -> Double { min(1, max(0, count - Double(index))) }

    /// How much of a leaf or flake is seen `reach` from its middle to its tip: none on the sun or moon, where two side by
    /// side would be eyes, and all of it a little way off.
    static func seen(at point: CGPoint, reach: Double, by disc: CGPoint?) -> Double {
        guard let disc else { return 1 }
        return BookLight.eased((hypot(point.x - disc.x, point.y - disc.y) - BookLight.discRadius - reach - 3) / 12)
    }

    private static func rainSlant(_ air: BookAir) -> Double { 0.2 + air.storm * 0.35 }

    private func drawRain(in context: GraphicsContext, air: BookAir, isDay: Bool) {
        let count = air.rain * 210
        for (index, drop) in particles.prefix(Int(count.rounded(.up))).enumerated() {
            let here = Self.presence(index, of: count)
            let length = 9 + drop.nearness * 20
            var streak = Path()
            streak.move(to: CGPoint(x: drop.x, y: drop.y))
            streak.addLine(to: CGPoint(x: drop.x - length * Self.rainSlant(air), y: drop.y + length))
            let color = isDay
                ? BookTint(250, 253, 255).color((0.4 + drop.nearness * 0.5) * here)
                : BookTint(196, 210, 246).color((0.22 + drop.nearness * 0.38) * here)
            context.stroke(streak, with: .color(color), lineWidth: 0.5 + drop.nearness * 0.9)
        }
    }

    private func drawSnow(in context: GraphicsContext, air: BookAir, disc: CGPoint?) {
        let count = air.snow * 230
        for (index, flake) in particles.prefix(Int(count.rounded(.up))).enumerated() {
            let radius = 0.7 + flake.nearness * flake.nearness * 2.6
            let seen = Self.seen(at: CGPoint(x: flake.x, y: flake.y), reach: radius, by: disc)
            guard seen > 0 else { continue }
            context.fillOval(
                at: CGPoint(x: flake.x, y: flake.y), radii: CGSize(width: radius, height: radius),
                BookTint(255, 255, 255), (0.45 + flake.nearness * 0.5) * Self.presence(index, of: count) * seen
            )
        }
    }

    private func drawLeaves(in context: GraphicsContext, air: BookAir, land: BookLand, isDay: Bool, disc: CGPoint?) {
        let amount = Self.drift(air, over: land)
        guard amount > 0 else { return }
        let tints = isDay ? Self.leafTints(land) : Self.leafTints(land).map(\.moonlit)
        // A third of them are left out, which is as full as the approved picture is.
        let count = amount * 70
        for (index, leaf) in particles.prefix(Int(count.rounded(.up))).enumerated() where Int(leaf.turn) % 3 > 0 {
            let place = CGPoint(x: leaf.x, y: 150 + leaf.y * 0.65)
            var turned = context
            turned.opacity *= Self.seen(at: place, reach: 2 + leaf.nearness * 2.4, by: disc)
            guard turned.opacity > 0 else { continue }
            turned.translateBy(x: place.x, y: place.y)
            turned.rotate(by: .radians(leaf.turn + leaf.y * 0.02))
            let radii = CGSize(width: 2 + leaf.nearness * 2.4, height: 1 + leaf.nearness * 1.2)
            turned.fillOval(at: .zero, radii: radii, tints[Int(leaf.turn) % 3 - 1], Self.presence(index, of: count))
        }
    }

    /// The wind's lines blow across while it blows, and none hangs there afterwards.
    private func drawGusts(in context: GraphicsContext, strength: Double) {
        guard strength > 0 else { return }
        let across = BookArt.size.width + 200
        for index in 0..<7 {
            let x = (Double(index * 70 + 100) + blown).truncatingRemainder(dividingBy: across) - 130
            let start = CGPoint(x: x, y: Double(190 + index * 37 % 150))
            var gust = Path()
            gust.move(to: start)
            gust.addQuadCurve(to: CGPoint(x: start.x + 74, y: start.y), control: CGPoint(x: start.x + 40, y: start.y - 9))
            gust.addQuadCurve(to: CGPoint(x: start.x + 126, y: start.y - 4), control: CGPoint(x: start.x + 108, y: start.y + 9))
            context.stroke(gust, with: .color(BookTint(255, 255, 255).color(strength * 0.4)), lineWidth: 1.2)
        }
    }

    private static func leafTints(_ land: BookLand) -> [BookTint] {
        switch land {
        case .spring: [BookTint(240, 175, 194), BookTint(255, 224, 230)]
        case .summer: [BookTint(76, 145, 82), BookTint(143, 196, 104)]
        case .autumn: [BookTint(212, 114, 42), BookTint(244, 176, 68)]
        case .winterBare, .winterSnow: [BookTint(201, 191, 168), BookTint(230, 221, 203)]
        }
    }
}
