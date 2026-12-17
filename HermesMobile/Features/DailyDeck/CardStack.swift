import SwiftUI

/// A swipeable stack of cards: swipe left for the next card, right to pull the previous
/// one back on top. Only the top two cards render content; the third is a bare edge
/// peeking out underneath, and the rest wait unseen so every card travels when the deck
/// fans. The page turns the moment the finger lifts (`index` changes then, while the old card
/// is still flying off), so the haptic, the pips and the new card's wake all answer the release.
/// Press and hold to fan the whole deck out, slide across it to pick a card, and let go to
/// jump there (`CardFan`). Light follows the hand (DESIGN.md § Light): during a swipe the mark of
/// the card coming to the top gathers light as it nears, and each fanned card's mark lights
/// above it, with a brighter light that hops to the pick. Under Reduce Motion the cards stay put while
/// dragging and crossfade on commit, the fan opens without moving, and no spark plays.
/// Callers own the horizontal padding and anything drawn over the stack.
struct CardStack<Page: Identifiable, Card: View, Edge: View>: View {
    let pages: [Page]
    @Binding var index: Int
    /// The page animating out of the stack (Not for Me); nil otherwise.
    var droppingID: Page.ID? = nil
    let tilt: (Page) -> Double
    /// The color of a card's light: its paper's glow, or its ink on a neutral card. Nil for a
    /// card that gives off none (it has no wake of its own).
    let glow: (Page) -> Color?
    /// Where a card's light gathers, in a seat of the given size: its top trailing corner unless told otherwise.
    var mark: (CGSize) -> CGPoint = { CGPoint(x: $0.width - 29, y: 29) }
    /// Called again on every frame of a drag, with only `contentOpacity` changing (on the card under the
    /// top one): keep what it returns cheap to rebuild, its words behind inputs that compare equal
    /// (`DeckPageView` wraps them in an equatable view).
    @ViewBuilder let card: (Page, _ contentOpacity: Double) -> Card
    /// What a card far down the stack shows: its bare paper.
    @ViewBuilder let edge: (Page) -> Edge

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Horizontal drag of the top card (negative: toward next). A positive drag pulls
    /// the previous card in from the left instead of moving the top one.
    @State private var dragX: CGFloat = 0
    /// Locks a drag to the axis it started on, so vertical scrolling never pages.
    @State private var dragAxis: Axis?
    /// True from the moment a drag turns horizontal until just after the finger lifts, so a swipe
    /// that began on a button turns the card without also pressing the button.
    @State private var isSwiping = false
    /// The same, for a card's own taps: `allowsHitTesting` doesn't cancel a press that was already down.
    @State private var swipeGuard = DeckSwipeGuard()
    /// A finger is down in the page drag. It falls back to false even when the drag is cancelled
    /// (a system gesture, a sheet arriving), which `onEnded` never hears about.
    @GestureState private var isTouching = false
    /// The card a finger over the fanned deck points at; nil while the deck is stacked.
    @State private var fanPick: Int?
    /// Fans the deck if the touch is still held, unmoved, when it fires.
    @State private var hold: Task<Void, Never>?
    /// The touch moved before the hold fired, so it is a swipe or a scroll, not a hold.
    @State private var holdMoved = false
    /// The card still flying off after its page was turned; nil once it has gone.
    @State private var leavingID: Page.ID?
    /// Counts fly-offs, so one that was cut short by the next touch never finishes late. A plain
    /// class read only in actions: it is current the moment it changes and never redraws the stack.
    @State private var flights = FlightCounter()

    /// How far past the edge a card flies, as a multiple of the stack's width.
    private static var fly: CGFloat { 1.4 }
    private static var peek: CGFloat { 8 }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            ZStack {
                ForEach(layers(width: width)) { layer in
                    cardView(layer, width: width, height: proxy.size.height)
                }
            }
            .overlay(alignment: .topLeading) {
                light(size: CGSize(width: width, height: max(proxy.size.height - Self.peek * 2, 1)),
                      stackHeight: proxy.size.height)
            }
            .padding(.bottom, Self.peek * 2)
            .contentShape(Rectangle())
            .environment(\.deckSwipeGuard, swipeGuard)
            .simultaneousGesture(drag(width: width))
            .simultaneousGesture(fan(width: width))
            .accessibilityElement(children: .contain)
            .accessibilityScrollAction { edge in
                switch edge {
                case .trailing, .bottom: advance(width: width)
                case .leading, .top: retreat(width: width)
                }
            }
            .accessibilityAction(named: Text(verbatim: "Next Card")) { advance(width: width) }
            .accessibilityAction(named: Text(verbatim: "Previous Card")) { retreat(width: width) }
        }
        // A cancelled drag never ends: put the card back and let it take touches again.
        .onChange(of: isTouching) { _, touching in
            guard !touching else { return }
            Task { @MainActor in
                // `onEnded` has run by now for a drag that ended; this is only the cancelled one.
                guard !isTouching, dragAxis != nil else { return }
                dragAxis = nil
                isSwiping = false
                swipeGuard.ended()
                if droppingID == nil { settle() }
            }
        }
        .hxSensoryFeedback(.impact(weight: .light), trigger: currentID)
        .hxSensoryFeedback(.selection, trigger: fanPick) { old, new in old != nil && new != nil }
        .hxSensoryFeedback(.impact(weight: .medium), trigger: fanPick == nil) { _, stacked in !stacked }
    }

    private var currentID: Page.ID? {
        pages.indices.contains(index) ? pages[index].id : nil
    }

    // MARK: Layers

    private struct Layer: Identifiable {
        let page: Page
        /// 0 is the top card; each level below sits a little lower and smaller.
        let depth: CGFloat
        let x: CGFloat
        /// Already swiped past: waiting off the left edge, unseen.
        var isAway = false
        /// Where the card sits in the fanned deck; nil while stacked.
        var fan: CardFan.Spot? = nil
        var id: Page.ID { page.id }
    }

    private var leavingPosition: Int? {
        guard let leavingID else { return nil }
        return pages.firstIndex { $0.id == leavingID }
    }

    /// Every card, in deck order. While the top card travels toward next (or drops),
    /// the ones under it rise by the same fraction, so committing never jumps.
    private func layers(width: CGFloat) -> [Layer] {
        guard pages.indices.contains(index) else { return [] }
        if let fanPick {
            return pages.indices.map { position in
                Layer(page: pages[position], depth: 0, x: 0,
                      fan: CardFan.spot(of: position, count: pages.count, width: width, picked: fanPick))
            }
        }
        // Under Reduce Motion nothing travels: a card that is away waits in place, unseen, and a turn is a crossfade.
        return CardDeal.seats(count: pages.count, index: index, leaving: leavingPosition, dragX: dragX,
                              width: width, isDropping: droppingID != nil, fly: reduceMotion ? 0 : Self.fly).map { seat in
            Layer(page: pages[seat.position], depth: seat.depth, x: seat.x, isAway: seat.isAway)
        }
    }

    @ViewBuilder
    private func cardView(_ layer: Layer, width: CGFloat, height: CGFloat) -> some View {
        let isTop = layer.fan == nil && !layer.isAway && layer.depth == 0 && layer.page.id == currentID
        let dropping = layer.page.id == droppingID
        let fan = layer.fan
        // Below the third card the deck is one edge thick: deeper cards wait behind it, unseen.
        let depth = min(max(layer.depth, 0), 2)
        Group {
            // Fanned, only the picked card shows its words; the rest are bare paper.
            if fan?.isPicked ?? (layer.depth < 1.5 && !layer.isAway) {
                card(layer.page, fan == nil ? max(0, 1 - Double(layer.depth) * 1.6) : 1)
            } else if fan != nil || (!layer.isAway && layer.depth < 3) {
                edge(layer.page)
            } else {
                // Unseen until the deck fans: nothing to build on each frame of a drag.
                Color.clear
            }
        }
        .scaleEffect(fan?.scale ?? (1 - 0.04 * depth) * (dropping ? 0.85 : 1), anchor: .bottom)
        // Cards under the top one sit a little askew, like a real deck; they straighten as they rise.
        .rotationEffect(.degrees(fan?.degrees ?? tilt(layer.page) * min(depth, 1)))
        .offset(x: fan?.x ?? layer.x,
                y: fan.map { $0.y - height * CardFan.rise } ?? Self.peek * depth + (dropping ? 140 : 0))
        .rotationEffect(.degrees(Double(layer.x / width) * 12), anchor: .bottom)
        .opacity(dropping ? 0 : fan != nil ? 1 : layer.isAway ? 0 : Double(min(max(3 - layer.depth, 0), 1)))
        // A card that has gone stays over the stack, so one sent away in code (a button's Next, a
        // crossfade under Reduce Motion) fades out over the card that replaces it.
        .zIndex(fan?.zIndex ?? (layer.isAway ? 1 : -Double(layer.depth)))
        .allowsHitTesting(isTop && !isSwiping)
        .accessibilityHidden(!isTop)
        .transition(.opacity)
    }

    // MARK: Moving

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { value in
                guard droppingID == nil else { return }
                if dragAxis == nil {
                    // A finger scrubbing the fanned deck never pages it.
                    dragAxis = fanPick == nil && abs(value.translation.width) > abs(value.translation.height)
                        ? .horizontal : .vertical
                }
                guard dragAxis == .horizontal else { return }
                if !isSwiping {
                    isSwiping = true
                    swipeGuard.began()
                    finishLeaving()
                }
                guard !reduceMotion else { return }
                dragX = resisted(value.translation.width)
            }
            .onEnded { value in
                defer {
                    swipeGuard.ended()
                    dragAxis = nil
                    // After this touch's own button release has been dropped.
                    if isSwiping { Task { @MainActor in isSwiping = false } }
                }
                guard dragAxis == .horizontal, droppingID == nil else { return }
                let moved = value.translation.width, flung = value.predictedEndTranslation.width
                if moved < -width * 0.3 || flung < -width * 0.6 {
                    advance(width: width)
                } else if moved > width * 0.3 || flung > width * 0.6 {
                    retreat(width: width)
                } else {
                    settle()
                }
            }
    }

    /// Press and hold to fan the deck out; the finger then picks a card, and letting go jumps there.
    /// A drag from touch-down with a timer rather than a `LongPressGesture`: a long press on the
    /// stack claims every touch, so taps on the card (opening it) never arrive.
    private func fan(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if let fanPick {
                    let pick = CardFan.index(atX: value.location.x, count: pages.count, width: width)
                    if pick != fanPick {
                        withAnimation(HXMotion.quickState(reduceMotion: reduceMotion)) { self.fanPick = pick }
                    }
                    return
                }
                if hypot(value.translation.width, value.translation.height) > 10 {
                    holdMoved = true
                    hold?.cancel()
                } else if hold == nil, !holdMoved, droppingID == nil, pages.count > 1 {
                    hold = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(400))
                        guard !Task.isCancelled, !holdMoved else { return }
                        finishLeaving()
                        withAnimation(HXMotion.card(reduceMotion: reduceMotion)) {
                            dragX = 0
                            fanPick = index
                        }
                    }
                }
            }
            .onEnded { _ in
                hold?.cancel()
                hold = nil
                holdMoved = false
                guard let pick = fanPick else { return }
                withAnimation(HXMotion.card(reduceMotion: reduceMotion)) {
                    index = pick
                    fanPick = nil
                }
            }
    }

    /// Past either end of the deck the card only gives a little.
    private func resisted(_ x: CGFloat) -> CGFloat {
        let atEnd = x < 0 ? index >= pages.count - 1 : index == 0
        return atEnd ? x * 0.2 : x
    }

    /// Turns the page now and lets the old card fly off after it: `index` moves at the release,
    /// and the card that was on top keeps its place in the hand until it has gone.
    private func advance(width: CGFloat) {
        guard index < pages.count - 1 else { return settle() }
        guard !reduceMotion else {
            withAnimation(HXMotion.crossfade) { index += 1 }
            return
        }
        finishLeaving()
        let flight = flights.count
        withoutAnimation {
            leavingID = pages[index].id
            index += 1
        }
        withAnimation(HXMotion.card(reduceMotion: reduceMotion)) {
            dragX = -Self.fly * width
        } completion: {
            // A swipe that began mid-flight already put the card away.
            guard flight == flights.count else { return }
            withoutAnimation {
                leavingID = nil
                dragX = 0
            }
        }
    }

    /// Puts a card that is still flying off away at once, so the next gesture starts from rest.
    private func finishLeaving() {
        flights.count += 1
        guard leavingID != nil else { return }
        withoutAnimation {
            leavingID = nil
            dragX = 0
        }
    }

    /// Pulls the previous card back over the top one, from wherever the drag left it.
    private func retreat(width: CGFloat) {
        guard index > 0 else { return settle() }
        guard !reduceMotion else {
            withAnimation(HXMotion.crossfade) { index -= 1 }
            return
        }
        finishLeaving()
        let incoming = min(0, -Self.fly * width + max(dragX, 0) * Self.fly)
        withoutAnimation {
            index -= 1
            dragX = incoming
        }
        withAnimation(HXMotion.card(reduceMotion: reduceMotion)) { dragX = 0 }
    }

    private func settle() {
        // A card still flying off has gone, not come back.
        finishLeaving()
        withAnimation(HXMotion.card(reduceMotion: reduceMotion)) { dragX = 0 }
    }

    // MARK: Light

    /// The stack's light, over the cards: the fan's marks while fanned, the light gathering on the
    /// next card's mark while a card is in the hand, and nothing at rest. At release the gathered
    /// light is gone and the new card's wake leaves from the same point.
    @ViewBuilder
    private func light(size: CGSize, stackHeight: CGFloat) -> some View {
        if let fanPick {
            ZStack(alignment: .topLeading) {
                ForEach(pages.indices, id: \.self) { position in
                    Circle()
                        .fill((glow(pages[position]) ?? .hxTextSecondary).opacity(0.55))
                        .frame(width: 5, height: 5)
                        .position(fanMark(position, picked: fanPick, size: size, stackHeight: stackHeight))
                }
                if pages.indices.contains(fanPick) {
                    HXSpark(color: glow(pages[fanPick]) ?? .hxTextSecondary, size: 8)
                        .position(fanMark(fanPick, picked: fanPick, size: size, stackHeight: stackHeight))
                        .animation(HXMotion.spark(reduceMotion: reduceMotion), value: fanPick)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
        } else if !reduceMotion, dragX != 0, droppingID == nil,
                  let gathering = CardDeal.gathering(count: pages.count, index: index, leaving: leavingPosition, dragX: dragX,
                                                     size: size, mark: mark(size), fly: Self.fly, peek: Self.peek),
                  let color = glow(pages[gathering.position]) {
            HXSpark(color: color)
                .scaleEffect(0.5 + gathering.strength * 0.7)
                .opacity(gathering.strength)
                .position(gathering.point)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func fanMark(_ position: Int, picked: Int, size: CGSize, stackHeight: CGFloat) -> CGPoint {
        CardFan.mark(of: CardFan.spot(of: position, count: pages.count, width: size.width, picked: picked),
                     size: size, stackHeight: stackHeight)
    }
}

/// Where each page of a `CardStack` sits while it is stacked, and where a swipe's light gathers.
/// Pure geometry, so the stack's promises (a turn never jumps, every card has a seat) are tests.
enum CardDeal {
    struct Seat: Equatable {
        let position: Int
        /// 0 is the top card; each level below sits a little lower and smaller.
        let depth: CGFloat
        let x: CGFloat
        /// Already swiped past: off the left edge, unseen.
        let isAway: Bool
    }

    /// One seat per page, in deck order. `leaving` is the page still flying off after `index`
    /// moved past it; it keeps the top seat until it has gone, so the turn looks the same the
    /// frame before and the frame after the release.
    static func seats(count: Int, index: Int, leaving: Int?, dragX: CGFloat, width: CGFloat,
                      isDropping: Bool, fly: CGFloat) -> [Seat] {
        let hand = hand(count: count, index: index, leaving: leaving, dragX: dragX, width: width,
                        isDropping: isDropping, fly: fly)
        return (0..<count).map { position in
            if position == hand.top {
                Seat(position: position, depth: 0, x: hand.x, isAway: false)
            } else if position < hand.top {
                Seat(position: position, depth: 0, x: -fly * width, isAway: true)
            } else {
                Seat(position: position, depth: CGFloat(position - hand.firstBelow + 1) - hand.rise, x: 0, isAway: false)
            }
        }
    }

    /// The card in the hand: which page it is, how far it has moved, and how far the cards under
    /// it have risen (0...1).
    private static func hand(count: Int, index: Int, leaving: Int?, dragX: CGFloat, width: CGFloat,
                             isDropping: Bool, fly: CGFloat) -> (top: Int, x: CGFloat, rise: CGFloat, firstBelow: Int) {
        let travel = width * 0.6
        if let leaving, leaving >= 0, leaving < count {
            return (leaving, dragX, min(max(-dragX / travel, 0), 1), leaving + 1)
        }
        if dragX > 0, index > 0 {
            // Pulling the previous card back in from the left, over the current one.
            let incoming = min(0, -fly * width + dragX * fly)
            return (index - 1, incoming, min(-incoming / travel, 1), index)
        }
        return (index, dragX, isDropping ? 1 : min(max(-dragX / travel, 0), 1), index + 1)
    }

    struct Gathering: Equatable {
        /// The page coming to the top.
        let position: Int
        /// 0 when the swipe starts, 1 when the card is all the way up.
        let strength: CGFloat
        /// Its mark, in the stack's points.
        let point: CGPoint
    }

    /// The light on the mark of the card a swipe is bringing to the top: the one rising from
    /// under the hand, or the previous one coming back in from the left. It gathers as the card
    /// nears, and is gone once the finger lifts (`leaving`); nil when the swipe leads to no card.
    /// `mark` is where a card's light sits, in the card's own points.
    static func gathering(count: Int, index: Int, leaving: Int?, dragX: CGFloat, size: CGSize, mark: CGPoint,
                          fly: CGFloat, peek: CGFloat) -> Gathering? {
        guard leaving == nil else { return nil }
        let hand = hand(count: count, index: index, leaving: nil, dragX: dragX, width: size.width,
                        isDropping: false, fly: fly)
        if dragX > 0 {
            // Pulling the previous card back: it turns about its bottom edge as it comes, and its mark with it.
            guard index > 0 else { return nil }
            let angle = Double(hand.x / size.width) * 12 * .pi / 180
            let dx = mark.x + hand.x - size.width / 2, dy = mark.y - size.height
            let point = CGPoint(x: size.width / 2 + dx * cos(angle) - dy * sin(angle),
                                y: size.height + dx * sin(angle) + dy * cos(angle))
            // As far along as the same pull would have brought the next card up.
            return Gathering(position: hand.top, strength: min(dragX / (size.width * 0.6), 1), point: point)
        }
        guard hand.firstBelow < count, hand.rise > 0 else { return nil }
        return Gathering(position: hand.firstBelow, strength: hand.rise,
                         point: CGPoint(x: mark.x, y: mark.y + peek * (1 - hand.rise)))
    }
}

/// Runs a state change with animations disabled, so a commit never replays as motion.
func withoutAnimation(_ change: () -> Void) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, change)
}

/// Counts a `CardStack`'s fly-offs.
final class FlightCounter {
    var count = 0
}

/// Where each card sits while a `CardStack` is fanned out, and which card a finger over the
/// fan points at. The fan is an arc of small cards along the bottom of the stack, centered
/// on its middle card, that always fits the stack's width.
enum CardFan {
    struct Spot: Equatable {
        let x: CGFloat
        let y: CGFloat
        let degrees: Double
        let scale: CGFloat
        let zIndex: Double
        let isPicked: Bool
    }

    /// How far above the stack's bottom edge the fan sits, as a share of the stack's height.
    static let rise: CGFloat = 0.3
    private static let scale: CGFloat = 0.42
    private static let pickedScale: CGFloat = 0.5
    private static let pickedLift: CGFloat = 28

    /// Horizontal distance between neighboring cards, so the whole fan spans at most 70%
    /// of `width`.
    static func spacing(count: Int, width: CGFloat) -> CGFloat {
        guard count > 1 else { return 0 }
        return min(40, width * 0.7 / CGFloat(count - 1))
    }

    /// The card at `position`: spread from the middle, dropping and turning toward each end.
    /// The picked card rises, grows, and sits on top.
    static func spot(of position: Int, count: Int, width: CGFloat, picked: Int) -> Spot {
        let offset = CGFloat(position) - CGFloat(count - 1) / 2
        let turn = count > 1 ? min(6, 40 / Double(count - 1)) : 0
        let isPicked = position == picked
        return Spot(
            x: offset * spacing(count: count, width: width),
            y: offset * offset * 2.5 - (isPicked ? pickedLift : 0),
            degrees: Double(offset) * turn,
            scale: isPicked ? pickedScale : scale,
            zIndex: isPicked ? Double(count) : Double(position),
            isPicked: isPicked
        )
    }

    /// Where a fanned card's light sits: just above the middle of its top edge. `size` is a
    /// card's size in the stack and `stackHeight` the stack's own height.
    static func mark(of spot: Spot, size: CGSize, stackHeight: CGFloat) -> CGPoint {
        // The card shrinks toward its bottom edge, turns about its middle, then moves to its spot.
        let fromMiddle = size.height * (0.5 - spot.scale) - 9
        let angle = spot.degrees * .pi / 180
        return CGPoint(x: size.width / 2 - fromMiddle * sin(angle) + spot.x,
                       y: size.height / 2 + fromMiddle * cos(angle) + spot.y - stackHeight * rise)
    }

    /// The card under a finger at `x`, in the stack's coordinates, clamped to the deck.
    static func index(atX x: CGFloat, count: Int, width: CGFloat) -> Int {
        guard count > 1 else { return 0 }
        let offset = (x - width / 2) / spacing(count: count, width: width)
        return min(max(Int((offset + CGFloat(count - 1) / 2).rounded()), 0), count - 1)
    }
}

/// What a swipe leaves behind for the card's own taps. A press that began on a button (the Looking
/// back card's answer, which fills the card's width) can still fire when the finger lifts after
/// turning the card, opening its sheet just as the card leaves (33f4cfb60a64). A tap that opens
/// something asks `swallowsTap()` first. A plain class read only in actions, so a swipe never
/// re-renders the cards.
final class DeckSwipeGuard {
    /// Long enough to cover the release of the touch that turned the card; short enough that a
    /// deliberate tap on the next card still lands.
    static let settle: TimeInterval = 0.4

    private var isSwiping = false
    private var endedAt: Date?

    func began() {
        isSwiping = true
    }

    func ended(at now: Date = .now) {
        guard isSwiping else { return }
        isSwiping = false
        endedAt = now
    }

    /// True while a swipe is under way and just after it ends.
    func swallowsTap(at now: Date = .now) -> Bool {
        if isSwiping { return true }
        guard let endedAt else { return false }
        return now.timeIntervalSince(endedAt) < Self.settle
    }
}

extension EnvironmentValues {
    /// The deck's swipe, for taps on a card in a `CardStack`; nil outside one.
    @Entry var deckSwipeGuard: DeckSwipeGuard?
}

extension Optional where Wrapped == DeckSwipeGuard {
    /// A tap on a card may act: no swipe is swallowing it. Always true outside a `CardStack` (Brain's pages).
    func allowsTap(at now: Date = .now) -> Bool {
        self?.swallowsTap(at: now) != true
    }
}
