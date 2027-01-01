import OSLog
import SwiftUI

/// Which page is up, and the turn to the next. `BookTurner` is what turns it.
@MainActor @Observable
final class BookPager {
    private(set) var current: BookPageKind
    /// Set only while a page turns.
    private(set) var turn: BookTurn?
    /// How far the turn is: 0 on the page it leaves, 1 on the page it goes to. Read it only where the paper is drawn,
    /// because it changes with every frame.
    private(set) var progress = 0.0
    /// At the first and the last page, how much the page gives to the finger, as a share of its width.
    private(set) var stretch = 0.0

    /// Goes up as each turn begins, so that `BookTurnLayer` can say once it is drawn.
    private(set) var turnCount = 0
    /// Where the paper is on screen now, which an animation doesn't say. `BookTurnLayer` writes it as it draws.
    @ObservationIgnored var shown = 0.0
    /// A view draws the turns. Without one, a turn that moves by itself is over at once.
    @ObservationIgnored var isOnScreen = false
    /// How often this turn's paper has been drawn.
    @ObservationIgnored private var drawings = 0
    /// What begins is on screen, so an animation has somewhere to start.
    @ObservationIgnored private var isDrawn = false
    /// He let go before that. It holds if nothing has moved the paper since.
    @ObservationIgnored private var waiting: (move: Int, then: (() -> Void)?)?
    /// The turn moves by itself, to the end when true.
    @ObservationIgnored private(set) var headedForEnd: Bool?
    /// Counts what moves the paper, so an animation that was caught doesn't land the page.
    @ObservationIgnored private var moves = 0

    init(on page: BookPageKind) { current = page }

    var isSettling: Bool { headedForEnd != nil }

    /// Goes straight to a page, with no turn. The leaf's picture goes with it.
    func show(_ page: BookPageKind) {
        moves += 1
        headedForEnd = nil
        still {
            if current != page { current = page }
            if turn != nil { turn = nil }
            if progress != 0 { progress = 0 }
        }
        shown = 0
    }

    func begin(_ turn: BookTurn) {
        moves += 1
        headedForEnd = nil
        still { (self.turn, progress, turnCount) = (turn, 0, turnCount + 1) }
        (shown, drawings, isDrawn, waiting) = (0, 0, false, nil)
    }

    /// The turn lies on screen as it began. `BookTurnLayer` says so.
    func turnIsDrawn() {
        let count = turnCount
        Task { [weak self] in
            // One frame more, so that what the turn needed to be made is not taken from its time.
            try? await Task.sleep(for: .milliseconds(17))
            guard let self, turnCount == count else { return }
            letGo()
        }
    }

    /// From here on the turn may move by itself. It does at once if that was asked meanwhile.
    private func letGo() {
        isDrawn = true
        guard let waiting, waiting.move == moves, let headedForEnd else { return }
        self.waiting = nil
        settle(finishes: headedForEnd, then: waiting.then)
    }

    func drew(_ progress: Double) {
        shown = progress
        drawings += 1
    }

    /// Under his finger.
    func follow(_ progress: Double) {
        guard turn != nil else { return }
        still { self.progress = min(1, max(0, progress)) }
        shown = self.progress
    }

    /// Lets go. The page goes on to the end, or falls back, and lands. `then` runs once it has, unless it was caught.
    func settle(finishes: Bool, then: (() -> Void)? = nil) {
        guard let turn else { return }
        let end = finishes ? 1.0 : 0
        moves += 1
        headedForEnd = finishes
        let move = moves
        // An animation that starts in the pass that first draws the turn is sometimes dropped, and then the page jumps.
        guard isDrawn || !isOnScreen else {
            waiting = (move, then)
            Task { [weak self, turnCount] in
                // If nothing says that it was drawn, the page still doesn't hang there.
                try? await Task.sleep(for: .milliseconds(300))
                if let self, self.turnCount == turnCount, !isDrawn { letGo() }
            }
            return
        }
        withAnimation(turn.leaf == nil ? HXMotion.crossfade : HXMotion.turn(left: abs(end - shown))) {
            progress = end
        } completion: { [weak self] in
            guard let self, moves == move else { return }
            if turn.leaf != nil { BookTurnLog.turned(drawings: drawings) }
            land()
            then?()
        }
    }

    /// Stops a page that moves by itself where it is. True when there was one.
    func hold() -> Bool {
        guard isSettling else { return false }
        moves += 1
        headedForEnd = nil
        follow(shown)
        return true
    }

    /// Ends the turn where it was going, or where letting go now would take it.
    func land() {
        guard let turn else { return }
        show(headedForEnd ?? BookTurnRule.finishes(done: progress, speed: 0) ? turn.to : turn.from)
    }

    /// The finger pulls where there is no page.
    func give(_ stretch: Double) { still { self.stretch = stretch } }
    func stopGiving() {
        guard stretch != 0 else { return }
        withAnimation(HXMotion.panel(reduceMotion: false)) { stretch = 0 }
    }

    private func still(_ change: () -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }

    #if DEBUG
    /// A turn stopped on its way, for tests: as `settle` leaves it while it is drawn.
    func hold(headedFor end: Bool, shown: Double) {
        (headedForEnd, self.shown) = (end, shown)
    }
    #endif
}

/// How turns go, in numbers only: nothing of a page is ever logged.
@MainActor
enum BookTurnLog {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "HermesMobile", category: "BookTurn")
    private static var turned = 0, jumped = 0, refused = 0

    /// Paper that was drawn only where it began has jumped to its end.
    static func turned(drawings: Int) {
        turned += 1
        if drawings < 3 {
            jumped += 1
            logger.notice("\(jumped) of \(turned) turns jumped")
        }
        logger.debug("turn \(turned) drew \(drawings) times")
    }

    /// No picture could be taken of a page, so its turn crossfades.
    static func refusedPicture() {
        refused += 1
        logger.notice("\(refused) page pictures refused")
    }
}

/// One turn, from a page to the one beside it.
struct BookTurn {
    let from, to: BookPageKind
    let isForward: Bool
    /// The paper that bends: the page being left, or on the way back the page before it. Nil crossfades.
    let leaf: BookLeaf?

    /// The page that lies flat under the leaf.
    var under: BookPageKind { isForward ? to : from }

    /// How far the leaf itself is turned. Back is the same movement reversed.
    func turned(at progress: Double) -> Double { isForward ? progress : 1 - progress }
}

/// What a page looked like as its turn began. It is only ever in memory, and only the turn holds it.
final class BookLeaf {
    let picture: UIImage
    /// The other side of the paper, which is plain.
    let back: BookTint

    init(picture: UIImage, back: BookTint) { (self.picture, self.back) = (picture, back) }
}

/// What a finger asks of the pages.
enum BookTurnRule {
    /// Points a second.
    static let flick = 600.0
    /// How far a drag across the whole page turns it.
    static let reach = 1.15

    /// Whether a drag is the page's: clearly sideways, not from the menu's edge, and nobody else's.
    static func takes(start: CGFloat, moved: CGSize, isOwned: Bool) -> Bool {
        !isOwned && catches(start: start) && abs(moved.width) > abs(moved.height) * 1.5
    }

    /// Whether a touch may take hold of a page that is moving. Not from the menu's edge.
    static func catches(start: CGFloat) -> Bool { start > DrawerSettle.bookEdgeWidth }

    /// - Parameter speed: toward the page the turn goes to. A flick the other way takes it back.
    static func finishes(done: Double, speed: Double) -> Bool { abs(speed) > flick ? speed > 0 : done > 0.3 }

    /// How much a page with none beyond it gives, for a pull that is a share of its width. Never more than 4%.
    static func stretch(_ pull: Double) -> Double { 0.04 * pull / (abs(pull) + 0.5) }
}

/// What a finger or the keyboard is busy with, so a drag there doesn't turn the page, and what the pages tell their
/// turn. Nothing watches it.
@MainActor
final class BookTouch {
    /// The sun or the hours have the finger.
    var isTaken = false
    /// He is typing or speaking.
    var isTyping = false
    var isSpeaking = false
    /// The colors each page wears now.
    var palettes: [BookPageKind: BookPalette] = [:]
    /// How much of each page's entrance has been drawn.
    var shares: [BookPageKind: Double] = [:]
    /// The pages whose picture has been drawn.
    var drawn: Set<BookPageKind> = []
}

extension EnvironmentValues {
    @Entry var bookTouch: BookTouch?
}
