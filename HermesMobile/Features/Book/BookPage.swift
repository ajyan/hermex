import SwiftUI

/// The book's pages. Unfinished words are kept by these names.
enum BookPageKind: String {
    case opening, question, us, letter, close, oneLine
    /// Not a page: the second field on the question's page.
    case followUp

    /// Its words are for the two of them, or for her, alone: dictation never leaves the phone to be tidied, and the page covers
    /// itself while the app isn't in front.
    var isPrivate: Bool { self == .us || self == .letter }

    /// The server's card for what he writes on the page. Quick lines, on the last page, go with the one line.
    var card: String? {
        switch self {
        case .oneLine: "line"
        case .question, .followUp: "question"
        case .us: "us"
        case .letter: "letter"
        case .opening, .close: nil
        }
    }
}

/// A page's shape: a picture above that fades into the ground, labels over it, words under it, and a foot that is in the
/// same place on every page (DESIGN.md § The book, Pages). Longer words climb over the picture, and scroll once they reach
/// `top`.
struct BookPageLayout<Picture: View, Top: View, Words: View, Main: View, Choices: View>: View {
    let palette: BookPalette
    /// The page has a field. The words then keep one place to scroll in: a second one would drop the keyboard and
    /// the microphone as they grow.
    var hasField = false
    /// When the words outgrow the page and change, their foot stays where it is instead of their top.
    var keepsFoot = false
    /// How much of the picture's foot fades into the ground, in the picture's points.
    var pictureFade: CGFloat = 160
    /// The most the ground fades in over the picture above the words. Less where something stands right over them.
    var wordsFade = BookPagePlan.wordsFade.upperBound
    /// How much of the picture stays, from its top, in its own points. Longer words scroll under it. At the accessibility
    /// sizes they have the whole page to scroll in, and take the picture with them.
    var least: CGFloat = 0
    /// Right above the capsule, on a page with a field.
    var microphone: BookMicrophone?
    /// There is no foot: the words fill all there is under the picture, and scroll there.
    var wordsFillPage = false
    /// Each part takes the page's points for one of the picture's.
    @ViewBuilder let picture: (_ scale: CGFloat) -> Picture
    @ViewBuilder let top: (_ scale: CGFloat) -> Top
    @ViewBuilder let words: (_ scale: CGFloat) -> Words
    /// The page's one capsule: `.hxPrimary(.large)`, or `.hxSecondary(.large)` while the page has no words of his.
    @ViewBuilder let main: () -> Main
    /// The quiet choices under it, a `BookQuietRow`. Their row is kept when there are none.
    @ViewBuilder let choices: () -> Choices

    @Environment(\.bookTouch) private var touch
    @Environment(\.bookArrival) private var arrival
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var scrolled = BookScrolled()
    /// How tall the labels over the picture are.
    @State private var labelsHeight: CGFloat = 0
    /// Where the field stands in the words.
    @State private var field: ClosedRange<CGFloat>?

    var body: some View {
        GeometryReader { proxy in
            // On a wide screen the page stays page-shaped, in the middle.
            let height = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            let width = min(proxy.size.width, height * 0.75)
            let scale = width / BookArt.size.width
            let over = scrollsPicture ? max(0, max(least, least > 0 ? BookFraming.largeTypeRoom : 0) * scale - proxy.safeAreaInsets.top - labelsHeight - BookPagePlan.clear) : 0
            ZStack(alignment: .top) {
                picture(scale)
                    .environment(\.bookPageHeight, height)
                    .overlay { BookArrivalNote() }
                    .overlay(alignment: .bottom) { fade.frame(height: pictureFade * scale) }
                    .frame(width: width, height: BookArt.size.height * scale)
                    .modifier(BookGoesWithWords(scrolled: scrolled))
                BookPageStack(
                    // A phone with no home bar still has a margin there.
                    above: proxy.safeAreaInsets.top, below: max(proxy.safeAreaInsets.bottom, HXSpace.lg),
                    pictureFoot: BookArt.size.height * scale, mostFade: wordsFade, wordsFillPage: wordsFillPage,
                    least: scrollsPicture ? 0 : least * scale, over: over
                ) {
                    fade
                        .modifier(BookGoesWithWords(scrolled: scrolled))
                    palette.ground.color()
                        // The picture above is still his to touch.
                        .allowsHitTesting(false)
                        .modifier(BookGoesWithWords(scrolled: scrolled))
                    top(scale)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { labelsHeight = $0 }
                    wordsInPlace(scale, over: over)
                    foot
                    VStack(spacing: 0) { microphone }
                        .padding(.horizontal, BookPageParts.gutter)
                }
                .frame(width: width, height: height)
            }
            .frame(width: proxy.size.width, height: height, alignment: .top)
            .background(palette.ground.color())
            .offset(y: -proxy.safeAreaInsets.top)
        }
        .environment(\.bookPalette, palette)
        .onChange(of: palette, initial: true) { if let page = arrival.page { touch?.palettes[page] = palette } }
        // The shared controls and the field follow the page's light too, not the phone's.
        .environment(\.colorScheme, palette == .night ? .dark : .light)
    }

    /// At the accessibility sizes only the capsule stays put: the choices come after the words, which need the room.
    private var choicesFollowWords: Bool { typeSize.isAccessibilitySize && !wordsFillPage }
    private var scrollsPicture: Bool { typeSize.isAccessibilitySize && !wordsFillPage }

    private var foot: some View {
        VStack(spacing: 0) {
            if !wordsFillPage {
                main().multilineTextAlignment(.center)
                if !choicesFollowWords { choices().frame(maxWidth: .infinity, minHeight: HXSpace.rowCompact) }
            }
        }
        .padding(.horizontal, BookPageParts.gutter)
    }

    @ViewBuilder
    private func wordsInPlace(_ scale: CGFloat, over: CGFloat) -> some View {
        let all = VStack(spacing: HXSpace.sm) {
            words(scale)
            if choicesFollowWords { choices().padding(.horizontal, BookPageParts.gutter) }
        }
        .padding(.top, HXSpace.sm)
        .padding(.bottom, HXSpace.md)
        if hasField || scrollsPicture {
            BookFittingScroll(control: keepsFoot || scrollsPicture ? nil : field) {
                ScrollView { all.coordinateSpace(.named(BookWholeOrHidden.words)).padding(.top, over) }
                    .scrollBounceBehavior(.basedOnSize)
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                        if scrollsPicture || scrolled.y != 0 { scrolled.y = scrollsPicture ? max(0, y) : 0 }
                    }
                    .onPreferenceChange(BookWholeOrHidden.Key.self) { field = $0 }
                    .defaultScrollAnchor(keepsFoot ? .bottom : nil, for: .sizeChanges)
                    .mask { BookSoftEdges() }
            }
        } else {
            ViewThatFits(in: .vertical) {
                all
                ScrollView { all }.mask { BookSoftEdges() }
            }
        }
    }

    private var fade: some View {
        LinearGradient(
            stops: [.init(color: palette.ground.color(0), location: 0), .init(color: palette.ground.color(), location: 0.88)],
            startPoint: .top, endPoint: .bottom
        )
        .allowsHitTesting(false)
    }
}

/// Words that scroll thin out at both ends, inside the margin they have there, so no line looks cut.
private struct BookSoftEdges: View {
    var body: some View {
        VStack(spacing: 0) {
            edge(from: .top, to: .bottom).frame(height: HXSpace.sm)
            Rectangle()
            edge(from: .bottom, to: .top).frame(height: HXSpace.md)
        }
    }

    private func edge(from start: UnitPoint, to end: UnitPoint) -> some View {
        LinearGradient(colors: [.clear, BookPalette.pill.color()], startPoint: start, endPoint: end)
    }
}

/// How far the words have taken the picture with them.
@MainActor @Observable
private final class BookScrolled {
    var y: CGFloat = 0
}

/// Only this follows the scrolling.
private struct BookGoesWithWords: ViewModifier {
    let scrolled: BookScrolled

    func body(content: Content) -> some View { content.offset(y: -scrolled.y) }
}

/// Where the field stands. Words that don't fit end before it or after it, never through it (`BookFittingScroll`).
struct BookWholeOrHidden: ViewModifier {
    static let words = "book words"
    let isOn: Bool

    struct Key: PreferenceKey {
        static let defaultValue: ClosedRange<CGFloat>? = nil
        static func reduce(value: inout ClosedRange<CGFloat>?, nextValue: () -> ClosedRange<CGFloat>?) { value = value ?? nextValue() }
    }

    func body(content: Content) -> some View {
        content.background {
            GeometryReader { proxy in
                let frame = proxy.frame(in: .named(Self.words))
                Color.clear.preference(key: Key.self, value: isOn ? frame.minY...max(frame.minY, frame.maxY) : nil)
            }
        }
    }
}

extension View {
    /// The words' scroll view shows all of this control or none of it, as the page opens.
    func bookWholeOrHidden(_ isOn: Bool = true) -> some View { modifier(BookWholeOrHidden(isOn: isOn)) }
}

/// Where the parts of a page stand, down the page.
struct BookPagePlan: Equatable {
    /// How far the ground fades in over the picture above the words. Less where they climb right under the labels.
    static let wordsFade: ClosedRange<CGFloat> = 28...84
    /// The least room between the labels and words that climb.
    static let clear: CGFloat = 16
    /// On a short phone, words with no foot under them reach over the picture's for this much.
    static let leastWords: CGFloat = 160
    /// The picture gives way rather than leave the words less room than this: over the keyboard, or on a short phone.
    static let wordsFloor: CGFloat = 200

    /// The words' room, and what of it they take.
    let words: ClosedRange<CGFloat>
    let fade: CGFloat
    let foot: CGFloat

    /// The most room there can be for the words.
    /// - Parameter least: how far down the page the picture stays clear of them.
    static func room(height: CGFloat, labels: CGFloat, foot: CGFloat, least: CGFloat = 0) -> CGFloat {
        let all = max(0, height - foot - labels - clear)
        return min(all, max(wordsFloor, height - foot - least))
    }

    /// How much of the words shows at once: all of them, or what there is room for, which ends above a control that isn't
    /// whole. A control near their top is cut after all: without it there would be hardly a word.
    static func window(of whole: CGFloat, room: CGFloat, control: ClosedRange<CGFloat>?) -> CGFloat {
        guard whole > room else { return whole }
        guard let control, control.lowerBound > wordsFloor / 2, control.lowerBound < room, control.upperBound > room else { return room }
        return control.lowerBound
    }

    /// - Parameters:
    ///   - labels: where the labels over the picture end.
    ///   - natural: how tall the words are, no more than `room`.
    ///   - foot: the foot's height, with the margin under it.
    init(height: CGFloat, labels: CGFloat, pictureFoot: CGFloat, natural: CGFloat, foot: CGFloat, mostFade: CGFloat = wordsFade.upperBound, wordsFillPage: Bool = false) {
        let end = height - foot
        self.foot = end
        let start = min(pictureFoot, max(0, end - (wordsFillPage ? Self.leastWords : natural)))
        words = start...max(start, wordsFillPage ? end : min(end, start + natural))
        fade = min(mostFade, max(Self.wordsFade.lowerBound, start - labels))
    }
}

/// Places a page's fade, ground, labels, words and foot by `BookPagePlan`.
private struct BookPageStack: Layout {
    let above, below, pictureFoot, mostFade: CGFloat
    let wordsFillPage: Bool
    let least: CGFloat
    /// How much of the picture lies over the words in their scroll view.
    let over: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 6 else { return }
        let across = ProposedViewSize(width: bounds.width, height: nil)
        let labels = above + subviews[2].sizeThatFits(across).height, capsule = below + subviews[4].sizeThatFits(across).height
        let foot = capsule + subviews[5].sizeThatFits(across).height
        let room = BookPagePlan.room(height: bounds.height, labels: labels, foot: foot, least: least)
        let natural = min(room, subviews[3].sizeThatFits(ProposedViewSize(width: bounds.width, height: room)).height)
        let plan = BookPagePlan(
            height: bounds.height, labels: labels, pictureFoot: pictureFoot - over, natural: natural, foot: foot,
            mostFade: mostFade, wordsFillPage: wordsFillPage
        )
        func place(_ index: Int, from y: CGFloat, height: CGFloat?) {
            subviews[index].place(at: CGPoint(x: bounds.minX, y: bounds.minY + y), proposal: ProposedViewSize(width: bounds.width, height: height))
        }
        let start = plan.words.lowerBound + over, fade = over > 0 ? min(mostFade, max(BookPagePlan.wordsFade.lowerBound, start - labels)) : plan.fade
        place(0, from: start - fade, height: fade)
        place(1, from: start, height: bounds.height - start)
        place(2, from: above, height: nil)
        place(3, from: plan.words.lowerBound, height: plan.words.upperBound - plan.words.lowerBound)
        place(4, from: bounds.height - capsule, height: nil)
        place(5, from: plan.foot, height: nil)
    }
}

extension EnvironmentValues {
    /// The whole page's height for its picture. The keyboard doesn't change it.
    @Entry var bookPageHeight: CGFloat = 0
}

/// Gives a scroll view its content's height, or all there is when that is less.
private struct BookFittingScroll: Layout {
    /// A control in it, by the content's points. Where there isn't room for all of it, the scroll view ends above it.
    var control: ClosedRange<CGFloat>?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let scroll = subviews.first else { return .zero }
        let whole = scroll.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: whole.width, height: BookPagePlan.window(of: whole.height, room: proposal.height ?? .infinity, control: control))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

// MARK: - The clock over the picture

/// What the clock and the battery are drawn in. Left to itself the system measures the pixels behind them and is slow to
/// change its mind, so the same sky got either. Each page says what stands behind them, and the book chooses by that alone.
enum BookClockInk {
    case dark, light

    /// Whichever reads better on `tint`.
    init(on tint: BookTint) {
        let light = tint.luminance
        self = (light + 0.05) / 0.05 > 1.05 / (light + 0.05) ? .dark : .light
    }

    var style: UIStatusBarStyle { self == .dark ? .darkContent : .lightContent }

    /// What each page on screen asks for. A page outside the book has no name.
    struct Key: PreferenceKey {
        static let defaultValue: [BookPageKind?: BookClockInk] = [:]
        static func reduce(value: inout [BookPageKind?: BookClockInk], nextValue: () -> [BookPageKind?: BookClockInk]) {
            value.merge(nextValue()) { $1 }
        }
    }
}

extension View {
    /// Says what stands behind the clock on this page.
    func bookBehindClock(_ tint: BookTint) -> some View { modifier(BookBehindClock(ink: BookClockInk(on: tint))) }

    /// Draws the clock as the page that is up asks. `isOff` leaves it to the system, for what lies over the book.
    func bookClock(of page: BookPageKind?, isOff: Bool = false) -> some View {
        backgroundPreferenceValue(BookClockInk.Key.self) { inks in
            BookStatusBar(style: isOff ? .default : inks[page]?.style ?? .default)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct BookBehindClock: ViewModifier {
    let ink: BookClockInk
    @Environment(\.bookArrival) private var arrival

    func body(content: Content) -> some View { content.preference(key: BookClockInk.Key.self, value: [arrival.page: ink]) }
}

/// SwiftUI takes the status bar's style from the last view controller inside a screen, and gives it back when that goes.
struct BookStatusBar: UIViewControllerRepresentable {
    let style: UIStatusBarStyle

    final class Controller: UIViewController {
        var style = UIStatusBarStyle.default {
            didSet { if style != oldValue { setNeedsStatusBarAppearanceUpdate() } }
        }
        override var preferredStatusBarStyle: UIStatusBarStyle { style }
        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.style = style }
}
