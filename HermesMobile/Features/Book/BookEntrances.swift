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
    /// The two of them: their footprints come up the path a step at a time, or the porch light comes on over their boots.
    case footprints
    /// The letter: the mobile over the crib stirs once, unless a new object comes into the room (`BookKeepsakeView`).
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

    /// The mobile's lean, in radians: two swings that die away.
    static func swing(_ share: Double) -> Double { 0.13 * sin(share * 4 * .pi) * pow(1 - share, 1.5) }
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
    /// A hard morning: only the light comes up.
    var isQuiet = false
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

    /// He can see the page lie there.
    var isSeen: Bool { isUp && isShown }

    /// How much of the arrival has been: 0 or 1, which `BookArriving` animates between.
    fileprivate var share: Double { reduceMotion ? 1 : held ?? (hasPlayed ? 1 : 0) }

    /// How much of one entrance has been. All of it on a page that has another.
    func share(of entrance: BookEntrance) -> Double {
        isQuiet || page.flatMap(BookEntrance.init(of:)) != entrance ? 1 : share
    }

    /// The dark over the picture before the light comes up.
    func veil(at share: Double) -> Double {
        guard page != nil, isQuiet || page.flatMap(BookEntrance.init(of:)) == .daylight else { return 0 }
        return (isQuiet ? 0.3 : 0.5) * (1 - BookLight.eased(share))
    }

    /// The page has landed, and its air stirs once and comes to rest. On a hard morning it stays still.
    var stirsAir: Bool { page != nil && isUp && !isQuiet && held == nil }

    var animation: Animation? { share < 1 || held != nil ? nil : HXMotion.arrive(reduceMotion: reduceMotion) }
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
        Moment(share: share, content: content)
            .animation(arrival.animation, value: share)
    }

    private struct Moment: View, Animatable {
        var share: Double
        let content: (Double) -> Content

        var animatableData: Double {
            get { share }
            set { share = newValue }
        }

        var body: some View { content(share) }
    }
}

/// The dark that lifts from a picture as its light comes up. It is on every page, so it also notes how far the page's
/// entrance is: a turn holds it there.
struct BookVeil: View {
    @Environment(\.bookArrival) private var arrival
    @Environment(\.bookTouch) private var touch

    var body: some View {
        BookArriving { share in
            let _ = note(share)
            BookPalette.night.ground.color().opacity(arrival.veil(at: share))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func note(_ share: Double) {
        if let page = arrival.page { touch?.shares[page] = share }
    }
}
