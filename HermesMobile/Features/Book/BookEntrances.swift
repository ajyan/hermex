import SwiftUI

/// How a page arrives, each from something in its own picture. It plays once a day, after the turn has landed, and
/// holds nothing up.
enum BookEntrance: CaseIterable {
    /// The opening page: the light comes up, and the weather settles.
    case daylight
    /// One line a day: the sun or the moon comes out.
    case sun
    /// The question: the lanterns of his earlier days light one after another.
    case lanterns
    /// The two of them: their footprints come up the path in a run of steps, or the porch light comes on over their boots.
    case footprints
    /// The letter: the mobile over the crib stirs once. It hangs still when a new object comes into the room (`BookKeepsakeView`).
    case mobile
    /// The last page: today's lantern is lit.
    case todaysLantern

    init?(of page: BookPageKind) {
        switch page {
        case .opening: self = .daylight
        case .oneLine: self = .sun
        case .question: self = .lanterns
        case .us: self = .footprints
        case .letter: self = .mobile
        case .close: self = .todaysLantern
        case .followUp: return nil
        }
    }

    /// What some entrances need to be there first.
    struct Subject: Equatable {
        var hasTraces, isTodayLit, hasArrivingLetter: Bool
    }

    /// Whether a page's entrance plays now. One that waits for its subject plays when he gives it. On a hard morning
    /// there is only the light to wait for.
    static func plays(on page: BookPageKind, isUp: Bool, hasPlayed: Bool, isQuiet: Bool = false, _ subject: Subject) -> Bool {
        guard isUp, !hasPlayed, let entrance = BookEntrance(of: page) else { return false }
        guard !isQuiet else { return true }
        switch entrance {
        case .footprints: return subject.hasTraces
        case .todaysLantern: return subject.isTodayLit
        case .mobile: return !subject.hasArrivingLetter
        case .daylight, .sun, .lanterns: return true
        }
    }

    // MARK: Its shape, for a share of its time from 0 to 1

    /// How brightly one of the earlier lanterns burns. They light in the order he wrote them.
    static func lit(lantern index: Int, of count: Int, at share: Double) -> Double {
        let start = 0.65 * Double(index) / Double(max(1, count - 1))
        return BookLight.eased((share - start) / 0.35)
    }

    /// How brightly today's lantern burns, and the glow that opens around it as it is lit, then goes.
    static func todaysLit(_ share: Double) -> Double { BookLight.eased(share / 0.4) }
    static func flare(_ share: Double) -> Double { todaysLit(share) * (1 - BookLight.eased((share - 0.4) / 0.6)) }

    /// How far one of the four boots is on its way to the ground.
    static func setDown(boot index: Int, at share: Double) -> Double {
        BookLight.eased((share - Double(index) * 0.22) / 0.3)
    }

    /// The mobile's lean, in radians: a stir that gathers, swings over and back, and dies away.
    static func swing(_ share: Double) -> Double {
        let share = min(1, max(0, share))
        return 0.09 * sin(share * 2.5 * .pi) * BookLight.eased(share / 0.25) * pow(1 - share, 1.2)
    }
    /// The lean of what hangs from its bar, which follows a moment later and swings a little further.
    static func swingBelow(_ share: Double) -> Double { 1.4 * swing((share - 0.08) / 0.92) }

    /// The glow of the sun or the moon comes first, then its face in it.
    static func sunGlow(_ share: Double) -> Double { BookLight.eased(share / 0.6) }
    static func sunFace(_ share: Double) -> Double { BookLight.eased((share - 0.4) / 0.6) }

    /// How much there is of a footprint that lies `along` the path, 0 at the page's foot and 1 at the door. The steps
    /// start one by one, run together and slow down at the door.
    static func printed(along: Double, at share: Double) -> Double {
        let start = 0.8 * (along - sin(.pi * (2 * along - 1)) / (4 * .pi))
        return BookLight.eased((share - start) / 0.2)
    }
}

/// What a page knows of its own arrival. Outside the book there is none, and everything is at rest.
struct BookArrival: Equatable {
    var page: BookPageKind?
    /// The page lies flat and no turn is under way. Otherwise nothing on it moves.
    var isUp = true
    /// Nothing lies over the book, and the app is in front.
    var isShown = true
    /// He has turned a page since the book opened.
    var hasTurned = false
    /// Its entrance has played today.
    var hasPlayed: Bool
    /// A hard morning: nothing moves, and on the opening page the light comes up.
    var isQuiet = false
    /// A new object comes into her room, or has come: that is the page's entrance, and the mobile hangs still.
    var hasNewObject = false
    var reduceMotion = false
    /// Holds the entrance at a share of its time: while the page turns, or for a picture of it.
    var held: Double?

    init(
        page: BookPageKind? = nil, isUp: Bool = true, hasPlayed: Bool? = nil, isQuiet: Bool = false, reduceMotion: Bool = false,
        held: Double? = nil
    ) {
        (self.page, self.isUp, self.hasPlayed) = (page, isUp, hasPlayed ?? (page == nil))
        (self.isQuiet, self.reduceMotion, self.held) = (isQuiet, reduceMotion, held)
    }

    /// The book is opening on this page: he hasn't turned to it.
    var isOpening: Bool { page != nil && !hasTurned }

    /// How long the page lies there before its entrance. As the book opens no turn has to come to rest, only the page to
    /// be on screen.
    var settle: TimeInterval { isOpening ? 0.034 : HXMotion.settle }

    /// He can see the page lie there.
    var isSeen: Bool { isUp && isShown }

    /// How much of the arrival has been: 0 or 1, which `BookArriving` animates between.
    fileprivate var share: Double { reduceMotion ? 1 : held ?? (hasPlayed ? 1 : 0) }

    /// How much of one entrance has been. All of it on a page that has another.
    func share(of entrance: BookEntrance) -> Double {
        isQuiet || entrance == .mobile && hasNewObject || page.flatMap(BookEntrance.init(of:)) != entrance ? 1 : share
    }

    /// The dark over the opening page's picture before its light comes up.
    func veil(at share: Double) -> Double {
        guard page.flatMap(BookEntrance.init(of:)) == .daylight else { return 0 }
        return (isQuiet ? 0.3 : 0.5) * (1 - BookLight.eased(share))
    }

    /// The page has landed, and its air stirs once and comes to rest. On a hard morning it stays still.
    var stirsAir: Bool { page != nil && isUp && !isQuiet && held == nil }

    /// How long the air keeps its pace before it settles: until the light is up, where a veil lifts from it.
    var airHolds: TimeInterval { veil(at: share) > 0 ? settle + 0.6 * HXMotion.daylightDuration : 0 }

    /// How much of a landing has been, for a count of them. At rest all of it has.
    static func landed(_ landings: Double) -> Double {
        let part = landings - landings.rounded(.down)
        return part == 0 ? 1 : part
    }

    var animation: Animation? {
        guard share == 1, held == nil else { return nil }
        return page == .opening ? HXMotion.daylight(reduceMotion: reduceMotion) : HXMotion.arrive(reduceMotion: reduceMotion)
    }
}

extension EnvironmentValues {
    @Entry var bookArrival = BookArrival()
}

/// Draws a part of the page at every moment of its entrance. At rest it draws once.
struct BookArriving<Content: View>: View {
    /// Nil follows the arrival itself, for the light.
    var entrance: BookEntrance?
    @ViewBuilder let content: (_ share: Double) -> Content

    @Environment(\.bookArrival) private var arrival

    var body: some View {
        let share = entrance.map(arrival.share(of:)) ?? arrival.share
        BookShare(share: share, content: content)
            .animation(arrival.animation, value: share)
    }
}

/// Makes its content anew at every share on the way to a new one.
private struct BookShare<Content: View>: View, Animatable {
    var share: Double
    let content: (Double) -> Content

    var animatableData: Double {
        get { share }
        set { share = newValue }
    }

    var body: some View { content(share) }
}

/// Draws what stirs once each time a page lands: a firefly, a flash. At rest, and under Reduce Motion, it is drawn once, at 1.
/// A turn holds it where it is. If the page falls back, it goes on from there.
struct BookLanding<Content: View>: View {
    @ViewBuilder let content: (_ share: Double) -> Content

    @Environment(\.bookArrival) private var arrival
    /// How often the page has landed. Between two whole numbers it is landing.
    @State private var landings = 0.0
    @State private var drawn = Drawn()

    /// What is on screen now, on the way to `landings`.
    private final class Drawn {
        var landings = 0.0
    }

    var body: some View {
        BookShare(share: landings) { now in
            drawn.landings = now
            return content(BookArrival.landed(now))
        }
            .task(id: arrival.stirsAir) {
                if !arrival.stirsAir, drawn.landings != landings {
                    var still = Transaction()
                    still.disablesAnimations = true
                    return withTransaction(still) { landings = drawn.landings }
                }
                // An animation has to start from something that is on screen already, so not in the page's first frame.
                guard arrival.stirsAir, !arrival.reduceMotion, (try? await Task.sleep(for: .milliseconds(34))) != nil else { return }
                let next = landings.rounded(.down) + 1
                withAnimation(HXMotion.landed(reduceMotion: false, left: next - landings)?.delay(arrival.airHolds)) { landings = next }
            }
    }
}

/// The dark that lifts from the opening page's scene as its light comes up.
struct BookVeil: View {
    @Environment(\.bookArrival) private var arrival

    var body: some View {
        if arrival.veil(at: 0) > 0 {
            BookArriving { share in BookPalette.night.ground.color().opacity(arrival.veil(at: share)) }
        }
    }
}

/// Notes how far a page's entrance is, so that a turn can hold it there.
struct BookArrivalNote: View {
    @Environment(\.bookArrival) private var arrival
    @Environment(\.bookTouch) private var touch

    var body: some View {
        BookArriving { share in
            let _ = note(share)
            Color.clear
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func note(_ share: Double) {
        if let page = arrival.page { touch?.shares[page] = share }
    }
}
