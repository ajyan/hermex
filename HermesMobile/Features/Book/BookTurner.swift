import SwiftUI

/// Turns the pages, for a finger, a button, VoiceOver and the arrow keys. The keyboard goes away first, one drag
/// turns one page, and a turn can be caught on its way.
@MainActor
final class BookTurner: ObservableObject {
    let pager: BookPager
    let touch = BookTouch()
    let keyboard: BookKeyboard

    // MARK: Set by the view

    var pages: [BookPageKind] = []
    var reduceMotion = false
    /// The page's width.
    var width: CGFloat = 0
    /// Takes the picture of a page that is about to bend. Nil when it can't be taken now, and then the page crossfades.
    /// It must not hold the turner, or his words would outlive the book.
    var leaf: (BookPageKind) -> BookLeaf? = { _ in nil }

    /// A page has turned since the book opened.
    private(set) var hasTurned = false
    /// The turn that waits for the keyboard to go.
    private(set) var waiting: Task<Void, Never>?
    private var hand: Hand?

    /// What one drag does, from its first movement to its last.
    private struct Hand {
        enum Hold { case page, end, keyboard, nothing }
        var hold: Hold
        /// 1 toward the next page, -1 toward the one before.
        let step: Int
        /// The turn's progress where it took hold, and where the finger was.
        var base = 0.0
        var origin: CGFloat
        var moved: CGFloat
        /// It took hold of a page that was moving, and this is where that was going.
        var headedForEnd: Bool?

        /// How far the finger has gone toward the page it turns to.
        var travel: Double { Double((moved - origin) * CGFloat(-step)) }
    }

    init(on page: BookPageKind, keyboard: BookKeyboard? = nil) {
        pager = BookPager(on: page)
        self.keyboard = keyboard ?? BookKeyboard()
    }

    // MARK: Unattended

    /// Turns one page. False when there is none that way, or one is still turning.
    @discardableResult
    func turn(_ step: Int) -> Bool {
        guard pager.turn == nil, hand == nil, waiting == nil, page(step) != nil else { return false }
        withoutKeyboard { turner in
            if turner.begin(step) { turner.pager.settle(finishes: true) }
        }
        return true
    }

    private func page(_ step: Int) -> BookPageKind? {
        guard let index = pages.firstIndex(of: pager.current), pages.indices.contains(index + step) else { return nil }
        return pages[index + step]
    }

    private func begin(_ step: Int) -> Bool {
        guard pager.turn == nil, let next = page(step) else { return false }
        let isForward = step > 0
        hasTurned = true
        let paper = reduceMotion ? nil : leaf(isForward ? pager.current : next)
        if paper == nil, !reduceMotion { BookTurnLog.refusedPicture() }
        pager.begin(BookTurn(
            from: pager.current, to: next, isForward: isForward, leaf: paper
        ))
        return true
    }

    /// The picture must show the page as it lands, so the keyboard is gone, and his last word kept, before it is taken.
    private func withoutKeyboard(_ go: @escaping (BookTurner) -> Void) {
        if touch.isTyping || keyboard.isUp { HXKeyboard.dismiss() }
        guard keyboard.isUp else { return go(self) }
        waiting = Task { [weak self, keyboard] in
            await keyboard.gone()
            guard let self, !Task.isCancelled else { return }
            waiting = nil
            go(self)
        }
    }

    // MARK: Under a finger

    /// A page is moving by itself, and a touch takes hold of it.
    var canCatch: Bool { pager.isSettling && pager.turn?.leaf != nil }

    /// - Parameters:
    ///   - moved: how far the finger is from where it touched, to the right.
    ///   - way: 1 for the next page, -1 for the one before, when the movement doesn't say.
    func dragBegan(_ moved: CGFloat, toward way: Int? = nil) {
        let headedForEnd = pager.headedForEnd
        if canCatch, let turn = pager.turn, pager.hold() {
            hand = Hand(hold: .page, step: turn.isForward ? 1 : -1, base: pager.progress, origin: moved, moved: moved, headedForEnd: headedForEnd)
            return
        }
        guard pager.turn == nil, waiting == nil else { return }
        let step = way ?? (moved < 0 ? 1 : -1)
        if page(step) == nil {
            hand = Hand(hold: .end, step: step, origin: moved, moved: moved)
        } else if reduceMotion {
            hand = Hand(hold: .nothing, step: step, origin: 0, moved: moved)
        } else {
            hand = Hand(hold: .keyboard, step: step, origin: moved, moved: moved)
            withoutKeyboard { turner in
                // The finger may have gone meanwhile.
                guard turner.hand?.hold == .keyboard else { return }
                let moved = turner.hand?.moved ?? 0
                turner.hand?.origin = moved
                turner.hand?.hold = turner.begin(step) ? .page : .nothing
            }
        }
    }

    func dragMoved(_ moved: CGFloat) {
        guard hand != nil else { return }
        hand?.moved = moved
        follow()
    }

    private func follow() {
        guard let hand, width > 0 else { return }
        switch hand.hold {
        case .page: pager.follow(hand.base + hand.travel / width * BookTurnRule.reach)
        case .end: pager.give(reduceMotion ? 0 : Double(-hand.step) * BookTurnRule.stretch(max(0, hand.travel / width)))
        case .keyboard, .nothing: break
        }
    }

    /// - Parameter speed: points a second, to the right.
    func dragEnded(_ moved: CGFloat, speed: CGFloat) {
        dragMoved(moved)
        guard let hand else { return }
        self.hand = nil
        let speed = Double(speed) * Double(-hand.step), done = width > 0 ? hand.travel / width * BookTurnRule.reach : 0
        switch hand.hold {
        case .page where hand.headedForEnd == true && speed > BookTurnRule.flick:
            // A second swipe that came before the first page had landed: that one lands, then the next turns.
            pager.settle(finishes: true) { [weak self] in self?.turnOnceDrawn(hand.step) }
        case .page:
            // A touch that only held it lets it go on.
            let isTap = abs(hand.moved - hand.origin) < 10 && abs(speed) < BookTurnRule.flick
            pager.settle(finishes: hand.headedForEnd.flatMap { isTap ? $0 : nil } ?? BookTurnRule.finishes(done: pager.progress, speed: speed))
        case .end:
            pager.stopGiving()
        case .nothing:
            if BookTurnRule.finishes(done: done, speed: speed) { turn(hand.step) }
        case .keyboard:
            guard BookTurnRule.finishes(done: done, speed: speed) else { return }
            let gone = waiting
            waiting = Task { [weak self] in
                await gone?.value
                guard let self, !Task.isCancelled else { return }
                waiting = nil
                turn(hand.step)
            }
        }
    }

    /// The next page's picture is of the screen, so the page that has just landed must be on it.
    private func turnOnceDrawn(_ step: Int) {
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(34))) != nil, let self else { return }
            waiting = nil
            turn(step)
        }
    }

    /// The system took the touch away. The page falls back.
    func dragLost() {
        hand = nil
        pager.stopGiving()
        if pager.turn != nil, !pager.isSettling { pager.settle(finishes: false) }
    }

    // MARK: Meanwhile

    /// The app leaves the front, the page changes its size, or the book goes: the turn is over, and its picture with it.
    /// A finger still down has nothing left to move.
    func finishNow() {
        hand = nil
        waiting?.cancel()
        waiting = nil
        pager.give(0)
        pager.land()
    }

    /// The book's pages changed. A page that has gone is never landed on, and one that came between is not skipped.
    func pagesChanged(to pages: [BookPageKind]) {
        self.pages = pages
        guard let turn = pager.turn else {
            if !pages.contains(pager.current), let first = pages.first { show(first) }
            return
        }
        let from = pages.firstIndex(of: turn.from), to = pages.firstIndex(of: turn.to)
        switch (from, to) {
        case (let from?, let to?): if to - from != (turn.isForward ? 1 : -1) { show(turn.from) }
        case (_?, nil): show(turn.from)
        case (nil, _?): show(turn.to)
        case (nil, nil): if let first = pages.first { show(first) }
        }
    }

    /// Goes straight to a page. A drag under way is over.
    func show(_ page: BookPageKind) {
        hand = nil
        pager.show(page)
    }
}

/// Whether the keyboard is up, and a way to wait until it has gone.
@MainActor
final class BookKeyboard {
    private(set) var isUp = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var watching: [NSObjectProtocol] = []
    private let center: NotificationCenter

    init(center: NotificationCenter = .default) {
        self.center = center
        for (name, isUp) in [(UIResponder.keyboardWillShowNotification, true), (UIResponder.keyboardDidHideNotification, false)] {
            watching.append(center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.changed(isUp) }
            })
        }
    }

    deinit { watching.forEach(center.removeObserver) }

    private func changed(_ isUp: Bool) {
        self.isUp = isUp
        if !isUp { release() }
    }

    private func release() {
        let waiting = waiting
        self.waiting = []
        waiting.forEach { $0.resume() }
    }

    /// Returns once it is gone, or after a second when the system never says so.
    func gone() async {
        guard isUp else { return }
        let limit = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            self?.changed(false)
        }
        await withCheckedContinuation { waiting.append($0) }
        limit.cancel()
    }
}
