import SwiftUI

/// Which page is up, and the one arriving. Buttons, drags and VoiceOver all turn through here.
@MainActor @Observable
final class BookPager {
    private(set) var current: BookPageKind
    /// The page on its way in.
    private(set) var arriving: BookPageKind?
    private(set) var isForward = true
    /// 0 as a turn starts, 1 when the new page is in place.
    private(set) var progress = 0.0

    init(on page: BookPageKind) { current = page }

    /// Goes straight to a page, with no turn.
    func show(_ page: BookPageKind) { (current, arriving, progress) = (page, nil, 0) }

    /// The pages changed. One that left gives its place to the first.
    func settle(in pages: [BookPageKind]) {
        let page = arriving ?? current
        if !pages.contains(page) || !pages.contains(current), let first = pages.first {
            show(pages.contains(page) ? page : first)
        }
    }

    /// Turns one page. False when there is none that way, or a page is still turning.
    @discardableResult
    func turn(by step: Int, in pages: [BookPageKind], reduceMotion: Bool) -> Bool {
        guard arriving == nil, let index = pages.firstIndex(of: current), pages.indices.contains(index + step) else {
            return false
        }
        let next = pages[index + step]
        (arriving, isForward) = (next, step > 0)
        withAnimation(HXMotion.panel(reduceMotion: reduceMotion)) {
            progress = 1
        } completion: {
            if self.arriving == next { self.show(next) }
        }
        return true
    }

    /// What a finished drag asks for: one page on, one back, or none. The first 24 pt are the menu's.
    static func step(from start: CGPoint, moved: CGSize) -> Int? {
        guard start.x > DrawerSettle.bookEdgeWidth, abs(moved.width) >= 40, abs(moved.width) > abs(moved.height) * 1.5 else {
            return nil
        }
        return moved.width < 0 ? 1 : -1
    }
}

/// What a finger or the keyboard is busy with, so a drag there doesn't turn the page. Nothing watches it.
@MainActor
final class BookTouch {
    /// The sun or the hours have the finger.
    var isTaken = false
    /// He is typing or speaking.
    var isWriting = false
}

extension EnvironmentValues {
    @Entry var bookTouch: BookTouch?
}

/// How one page gives way to the next: a plain slide, or a crossfade under Reduce Motion. A bending page replaces
/// this view and nothing else.
struct BookPageTurn: View, Animatable {
    let pages: [BookPage]
    let current: BookPageKind
    let arriving: BookPageKind?
    let isForward: Bool
    var progress: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width * (isForward ? 1 : -1)
            ZStack {
                ForEach(shown) { page in
                    let isArriving = page.kind == arriving
                    page.content
                        .offset(x: reduceMotion || arriving == nil ? 0 : width * (isArriving ? 1 - progress : -progress))
                        .compositingGroup()
                        .opacity(reduceMotion && isArriving ? progress : 1)
                        .zIndex(isArriving ? 1 : 0)
                        .accessibilityHidden(arriving != nil && !isArriving)
                }
            }
        }
        .allowsHitTesting(arriving == nil)
    }

    /// A page that has just left the book still leaves one to show.
    private var shown: [BookPage] {
        let shown = pages.filter { $0.kind == current || $0.kind == arriving }
        return shown.isEmpty ? Array(pages.prefix(1)) : shown
    }
}
