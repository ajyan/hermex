import SwiftUI

/// The app's one set of motion curves (DESIGN.md § Motion). Pick by what is moving, never by
/// screen. Under Reduce Motion a curve snaps (`nil`); a panel, which must still read as a
/// change, crossfades instead. Do not substitute a shorter ease.
enum HXMotion {
    /// What a panel does under Reduce Motion, and what the deck does instead of flying a card.
    static let crossfade: Animation = .easeInOut(duration: crossfadeDuration)
    static let crossfadeDuration = 0.2
    /// Rows in a list arriving one after another.
    static let rowStagger = 0.08
    /// Dots in a calendar or strip filling one after another.
    static let dotStagger = 0.025
    /// How long `draw` runs, for what has to follow a ring or a count once it is done.
    static let drawDuration = 1.2
    /// A beat after a card comes to rest, before an entrance on it starts.
    static let settle = 0.25
    /// How long a finished lift's result stays on its card before the card folds.
    static let landing = 1.1
    /// Things lighting up one after another on a card: the seal after the words, then each connection.
    static let lightStagger = 0.16

    // MARK: Controls

    /// A control pressed down and released.
    static func press(duration: Double, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .smooth(duration: duration, extraBounce: 0)
    }

    /// A small state flip: a pick, a rating, a toggle, a hint or control chrome showing or hiding.
    static func quickState(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.16)
    }

    /// Expanding or collapsing in place: show more, a peek, a section opening.
    static func disclosure(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .smooth(duration: 0.18, extraBounce: 0)
    }

    /// The chat composer's and the session search's chrome growing and shrinking.
    static func chrome(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .smooth(duration: 0.22, extraBounce: 0)
    }

    /// Scrolling to a row in code: the latest message, last night, the current exercise.
    static func scroll(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.20)
    }

    // MARK: Content and surfaces

    /// Content replaced in place: the next page, a new question, a refreshed chart, list rows
    /// added or removed.
    static func swap(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .smooth(duration: 0.25, extraBounce: 0)
    }

    /// A surface arriving or leaving over the screen: the drawer, a toast, an opened card, a
    /// picker over the composer.
    static func panel(reduceMotion: Bool) -> Animation {
        reduceMotion ? crossfade : .smooth(duration: 0.3, extraBounce: 0)
    }

    /// A deck card moving: swiped, flown off, pulled back, settled, fanned, or dropped. Under
    /// Reduce Motion the deck turns its page with `crossfade` instead.
    static func card(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.15)
    }

    /// Under Reduce Motion, content that has to change its place: it fades out where it was (`hxFadesBetweenPlaces`), is
    /// moved by this while it can't be seen, and fades in where it is now.
    static let changePlaces = Animation(HXStep(at: crossfadeDuration))

    // MARK: Reveals

    /// A row or tile arriving as its card comes on top. Stagger a list with `delay`, stepping by
    /// `rowStagger`.
    static func reveal(reduceMotion: Bool, delay: Double = 0) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.35).delay(delay)
    }

    /// A mark landing: a dot filling, a star, a seal, a bot's reaction.
    static func pop(reduceMotion: Bool, delay: Double = 0) -> Animation? {
        reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.3).delay(delay)
    }

    /// A number counting up or a ring drawing itself, once.
    static func draw(reduceMotion: Bool, delay: Double = 0) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: drawDuration).delay(delay)
    }

    /// Atlas at work: one soft pulse that repeats until words arrive (`HXWorkingMark`). The only
    /// repeating curve; Reduce Motion holds the mark still. `step` (of `steps`) starts a star that
    /// far into the 1.6 s, so the light hops from one of the mark's stars to the next.
    static func breathe(reduceMotion: Bool, step: Int = 0, of steps: Int = 1) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 1.6).repeatForever(autoreverses: false)
            .delay(1.6 * Double(step) / Double(max(steps, 1)))
    }

    /// The book's sun drifting back to now after the reader lets the hours go. Reduce Motion snaps.
    static func drift(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.9)
    }

    /// The rest of a page's turn once he lets go, or all of it for a button. `left` is the share still to go. It
    /// is over as the paper leaves the screen, so it doesn't slow to a stop there.
    static func turn(left: Double) -> Animation {
        .timingCurve(0.3, 0.4, 0.7, 0.85, duration: max(0.18, 0.42 * left))
    }

    /// How long a page of the book takes to arrive.
    static let arrivalDuration = 1.2

    /// A page of the book arriving in its own way (`BookEntrance`), which shapes this even pace itself.
    static func arrive(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : Animation(HXSteady(duration: arrivalDuration))
    }

    /// The light coming up on the book's opening page (`BookVeil`), which he waits for.
    static let daylightDuration = 0.7

    static func daylight(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : Animation(HXSteady(duration: daylightDuration))
    }

    /// What stirs once as a page of the book lands, as long as its air takes to settle. `left` is the share still to go.
    static func landed(reduceMotion: Bool, left: Double = 1) -> Animation? {
        reduceMotion ? nil : Animation(HXSteady(duration: 1.6 * left))
    }

    // MARK: Light

    /// A shell of light crossing a card's stars once, as the card comes on top or opens
    /// (`hxWake`, DESIGN.md § Light). Reduce Motion plays nothing.
    static func wake(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 1.1)
    }

    /// A spark crossing from one thing to another: the fan's light hopping to the card under
    /// the finger, a page's light reaching what it links to. Reduce Motion snaps.
    static func spark(reduceMotion: Bool, delay: Double = 0) -> Animation? {
        reduceMotion ? nil : .smooth(duration: 0.4, extraBounce: 0).delay(delay)
    }

    // MARK: Chat

    /// Expanding or collapsing the clarification card above the composer. The
    /// card slides its own height past the bar's bottom edge on one ease-out
    /// clock, sized like the keyboard's; Reduce Motion snaps.
    static func clarificationToggle(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.22)
    }

    // MARK: Transitions

    static func bottomOverlayTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    static func disclosureTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top))
    }

    /// One piece of content replacing another in place (a card's front and back, a question and
    /// its answer): a blur crossfade, a plain fade under Reduce Motion.
    static func replaceTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.blurReplace)
    }

    /// What a new surface fades in over: it stays until it is covered, then goes at once.
    static var coveredTransition: AnyTransition { .opacity.animation(.linear(duration: 0.01).delay(0.35)) }

    /// An answer folding into the line it belongs to (a set's "2 left"): it rises into place as the choices
    /// under it close, and leaves by fading.
    static func foldInTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 16)), removal: .opacity)
    }

    /// Entrance for a transcript row born moments ago: user rows fade up,
    /// assistant rows fade. The animation rides on the transition itself, so
    /// the row animates without wrapping the message append in `withAnimation`
    /// and without animating layout (the bottom anchor still snaps). Removal
    /// stays instant so an optimistic rollback never lingers. Reduce Motion
    /// disables the entrance entirely.
    static func freshRowTransition(isUserRow: Bool, reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .identity }
        let insertion: AnyTransition = isUserRow ? .opacity.combined(with: .offset(y: 8)) : .opacity
        return .asymmetric(insertion: insertion, removal: .identity)
            .animation(.smooth(duration: 0.22, extraBounce: 0))
    }
}

extension View {
    /// Crossfades once on `HXMotion.swap` when `phase` changes: a placeholder giving way to
    /// content, content giving way to a failure, a section arriving. Key it on a cheap
    /// discriminator (loading, loaded, failed), never on the payload, so a refresh that brings
    /// new data doesn't animate the whole screen. Reduce Motion snaps.
    func hxLoadSwap(_ phase: some Hashable) -> some View {
        modifier(HXLoadSwap(phase: AnyHashable(phase)))
    }
}

private struct HXLoadSwap: ViewModifier {
    let phase: AnyHashable
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(HXMotion.swap(reduceMotion: reduceMotion), value: phase)
    }
}

/// Holds everything where it was until `at`, and then has it where it belongs.
struct HXStep: CustomAnimation {
    let at: TimeInterval

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        time < at ? .zero : nil
    }
}

extension View {
    /// Under Reduce Motion, fades out and in again as `value` changes, around `HXMotion.changePlaces`.
    func hxFadesBetweenPlaces<Value: Equatable>(reduceMotion: Bool, value: Value) -> some View {
        keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? value : nil) { content, opacity in
            content.opacity(opacity)
        } keyframes: { _ in
            CubicKeyframe(0, duration: HXMotion.crossfadeDuration)
            CubicKeyframe(1, duration: HXMotion.crossfadeDuration)
        }
    }
}

/// An even pace that waits for the screen: when the app misses frames, it goes on from where it was instead of jumping to
/// where it would have been. For what plays once and has to be seen.
struct HXSteady: CustomAnimation {
    let duration: TimeInterval
    /// The most one frame moves it.
    static let longestFrame: TimeInterval = 1.0 / 30

    /// The animation's own time.
    struct Clock: AnimationStateKey {
        static let defaultValue = Clock()
        private(set) var gone: TimeInterval = 0
        private var last: TimeInterval = 0

        mutating func frame(at time: TimeInterval) {
            gone += min(HXSteady.longestFrame, max(0, time - last))
            last = max(time, last)
        }
    }

    func animate<V: VectorArithmetic>(value: V, time: TimeInterval, context: inout AnimationContext<V>) -> V? {
        context.state[Clock.self].frame(at: time)
        let gone = context.state[Clock.self].gone
        return gone < duration ? value.scaled(by: gone / duration) : nil
    }
}
