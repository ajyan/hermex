import SwiftUI

// The light a card gives off when something happens to it (DESIGN.md § Light). Light is an
// event: it plays once, in the paper of the thing it belongs to, and then nothing redraws.
// No line is ever drawn, between two things or inside one: light is points, and it travels.

/// A card's stars: fixed points scattered over it, the call's mind (`MindNetwork`) at a card's
/// size and without its fibers. Built from a seed so a card keeps its own sky, and invisible
/// until a wake lights it.
struct HXStarField {
    struct Star {
        /// Position in the unit square.
        let x: CGFloat
        let y: CGFloat
        let radius: CGFloat
    }

    let stars: [Star]

    init(seed: String, count: Int = 56) {
        var random = SplitMix(seed: seed.unicodeScalars.reduce(UInt64(1469598103934665603)) { ($0 ^ UInt64($1.value)) &* 1099511628211 })
        stars = (0..<count).map { _ in
            Star(x: 0.04 + random.unit() * 0.92, y: 0.03 + random.unit() * 0.94, radius: 0.55 + random.unit())
        }
    }

    /// The field for `seed`, built once. Fields are small (56 stars) and a deck has a dozen cards.
    @MainActor
    static func cached(_ seed: String) -> HXStarField {
        if let field = cache[seed] { return field }
        if cache.count > 64 { cache.removeAll() }
        let field = HXStarField(seed: seed)
        cache[seed] = field
        return field
    }

    @MainActor private static var cache: [String: HXStarField] = [:]

    /// How brightly a star `distance` points from the wake's origin shines at `progress` (0...1)
    /// of a wake that reaches `reach` points: brightest as the shell passes, a short afterglow
    /// behind it, and nothing at all before the wake starts or once it has ended.
    static func brightness(distance: CGFloat, progress: Double, reach: CGFloat) -> Double {
        guard progress > 0, progress < 1 else { return 0 }
        let front = CGFloat(progress) * (reach + shellWidth)
        let gap = Double((distance - front) / shellWidth)
        let shell = exp(-gap * gap)
        let afterglow = distance < front ? exp(-Double(front - distance) / Double(shellWidth * 2.5)) * 0.6 : 0
        let envelope = min(1, progress * 10) * (1 - progress)
        return max(shell, afterglow) * envelope
    }

    private static let shellWidth: CGFloat = 56

    private struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed }

        mutating func unit() -> CGFloat {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            z ^= z >> 31
            return CGFloat(z >> 11) / CGFloat(1 << 53)
        }
    }
}

/// One wake drawn at a moment: `phase` counts wakes, and its fraction is how far the current
/// one has run. At a whole number the view is empty, so a card at rest draws nothing; SwiftUI
/// re-evaluates the body only while `phase` is animating.
private struct HXWakeLight: View, Animatable {
    var phase: Double
    let seed: String
    let origin: (CGSize) -> CGPoint
    let color: Color

    @Environment(\.colorScheme) private var colorScheme

    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        let progress = phase - phase.rounded(.down)
        if progress > 0 {
            let field = HXStarField.cached(seed)
            // Light adds on a dark card and inks on a light one.
            let additive = colorScheme == .dark
            Canvas(rendersAsynchronously: false) { context, size in
                if additive { context.blendMode = .plusLighter }
                let origin = origin(size)
                let reach = [CGPoint.zero, CGPoint(x: size.width, y: 0), CGPoint(x: 0, y: size.height),
                             CGPoint(x: size.width, y: size.height)]
                    .map { hypot($0.x - origin.x, $0.y - origin.y) }.max() ?? 0
                let points = field.stars.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
                let lit = points.map {
                    HXStarField.brightness(distance: hypot($0.x - origin.x, $0.y - origin.y), progress: progress, reach: reach)
                }
                for (index, star) in field.stars.enumerated() {
                    let light = lit[index]
                    guard light > 0.012 else { continue }
                    let radius = star.radius * (1 + light * 1.3)
                    if light > 0.12 {
                        context.fill(Self.dot(points[index], radius * 4.2), with: .color(color.opacity(light * 0.16)))
                    }
                    context.fill(Self.dot(points[index], radius), with: .color(color.opacity(light)))
                }
            }
        }
    }

    private static func dot(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }
}

/// A point of light: a core and its halo, in the paper of what it belongs to. It marks where
/// light is (a spark in flight, the fan's pick), so it is never a control and never Nous blue.
struct HXSpark: View {
    let color: Color
    var size: CGFloat = 6

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .background {
                Circle().fill(color.opacity(0.22)).frame(width: size * 3.4, height: size * 3.4)
            }
            .frame(width: size, height: size)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A spark crossing from one point to another, drawn at `progress` of its flight (0...1) in the
/// space of the view it overlays. It fades in as it leaves and out as it lands, and at either
/// end it draws nothing, so animate `progress` from 0 to 1 on `HXMotion.spark` to send one.
struct HXSparkFlight: View, Animatable {
    var progress: Double
    let from: CGPoint
    let to: CGPoint
    let color: Color

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        if progress > 0, progress < 1 {
            // A slight arc, so the spark flies rather than slides.
            let lift = sin(progress * .pi) * min(12, hypot(to.x - from.x, to.y - from.y) * 0.08)
            HXSpark(color: color)
                .opacity(min(1, progress * 6) * min(1, (1 - progress) * 6))
                .position(x: from.x + (to.x - from.x) * progress, y: from.y + (to.y - from.y) * progress - lift)
        }
    }
}

/// A ring of stars closing in on what it surrounds, once per count: a phrase heard by the mic.
/// `phase` counts rings and its fraction is how far the current one has closed; at a whole
/// number nothing is drawn. Points, never a stroked circle (DESIGN.md § Light).
struct HXStarRing: View, Animatable {
    var phase: Double
    let color: Color
    /// How far outside the view's own edge the ring starts.
    var reach: CGFloat = 22

    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    var body: some View {
        let progress = phase - phase.rounded(.down)
        if progress > 0 {
            Canvas(rendersAsynchronously: false) { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let inner = min(size.width, size.height) / 2 - reach
                let radius = inner + reach * (1 - progress)
                let light = min(1, progress * 5) * (1 - progress)
                for star in 0..<Self.stars {
                    let angle = Double(star) / Double(Self.stars) * 2 * .pi + phase.rounded(.down) * 0.4
                    let dot: CGFloat = star.isMultiple(of: 2) ? 1.6 : 1.1
                    let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                    context.fill(Path(ellipseIn: CGRect(x: point.x - dot, y: point.y - dot, width: dot * 2, height: dot * 2)),
                                 with: .color(color.opacity(light)))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private static let stars = 16
}

extension View {
    /// Something that lights up once as it arrives: when `isFresh` it starts small and unseen and
    /// lands on `pop` after `delay`; otherwise it is simply there, so drawing its card again
    /// replays nothing. `again` re-lands it in place when it changes (an edited answer's seal).
    func hxIgnites<Again: Equatable>(fresh isFresh: Bool, delay: Double = 0, again: Again) -> some View {
        modifier(HXIgnite(startsLit: !isFresh, delay: delay, again: again))
    }

    func hxIgnites(fresh isFresh: Bool, delay: Double = 0) -> some View {
        modifier(HXIgnite(startsLit: !isFresh, delay: delay, again: 0))
    }
}

private struct HXIgnite<Again: Equatable>: ViewModifier {
    let delay: Double
    let again: Again

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLit: Bool

    init(startsLit: Bool, delay: Double, again: Again) {
        self.delay = delay
        self.again = again
        _isLit = State(initialValue: startsLit)
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(isLit ? 1 : 0.6)
            .opacity(isLit ? 1 : 0)
            .onAppear {
                guard !isLit else { return }
                withAnimation(HXMotion.pop(reduceMotion: reduceMotion, delay: delay)) { isLit = true }
            }
            .onChange(of: again) {
                guard !reduceMotion else { return }
                // Out in this pass and back in the next: both in one pass would be no change at all.
                withoutAnimation { isLit = false }
                Task { @MainActor in
                    withAnimation(HXMotion.pop(reduceMotion: false)) { isLit = true }
                }
            }
    }
}

extension View {
    /// Sends one shell of light across this view's own stars, out from `origin` (a point in the
    /// view, given its size), each time `trigger` changes and `plays` agrees: a card coming on top, a card
    /// opening. The stars sit behind the content, in `color` (the card's paper glow), and are
    /// gone when the shell has passed. Under Reduce Motion nothing plays.
    func hxWake<Trigger: Equatable>(
        _ trigger: Trigger,
        seed: String,
        from origin: @escaping (CGSize) -> CGPoint,
        color: Color,
        plays: @escaping (_ old: Trigger, _ new: Trigger) -> Bool = { _, _ in true }
    ) -> some View {
        modifier(HXWake(trigger: trigger, seed: seed, origin: origin, color: color, plays: plays))
    }
}

private struct HXWake<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    let seed: String
    let origin: (CGSize) -> CGPoint
    let color: Color
    let plays: (Trigger, Trigger) -> Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How many wakes have been sent; the light draws the one in flight.
    @State private var phase = 0.0

    func body(content: Content) -> some View {
        content
            .background {
                HXWakeLight(phase: phase, seed: seed, origin: origin, color: color)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onChange(of: trigger) { old, new in
                guard !reduceMotion, plays(old, new) else { return }
                // A wake cut short by the next one starts over from its origin.
                phase = phase.rounded(.down)
                withAnimation(HXMotion.wake(reduceMotion: reduceMotion)) { phase += 1 }
            }
    }
}
