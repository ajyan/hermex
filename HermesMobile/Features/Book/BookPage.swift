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

    var body: some View {
        GeometryReader { proxy in
            // On a wide screen the page stays page-shaped, in the middle.
            let height = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            let width = min(proxy.size.width, height * 0.75)
            let scale = width / BookArt.size.width
            ZStack(alignment: .top) {
                picture(scale)
                    .environment(\.bookPageHeight, height)
                    .overlay { BookArrivalNote() }
                    .overlay(alignment: .bottom) { fade.frame(height: pictureFade * scale) }
                    .frame(width: width, height: BookArt.size.height * scale)
                BookPageStack(
                    // A phone with no home bar still has a margin there.
                    above: proxy.safeAreaInsets.top, below: max(proxy.safeAreaInsets.bottom, HXSpace.lg),
                    pictureFoot: BookArt.size.height * scale, mostFade: wordsFade, wordsFillPage: wordsFillPage
                ) {
                    fade
                    palette.ground.color()
                        // The picture above is still his to touch.
                        .allowsHitTesting(false)
                    top(scale)
                    wordsInPlace(scale)
                    foot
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
    private func wordsInPlace(_ scale: CGFloat) -> some View {
        let all = VStack(spacing: HXSpace.sm) {
            words(scale)
            if choicesFollowWords { choices().padding(.horizontal, BookPageParts.gutter) }
        }
        .padding(.top, HXSpace.sm)
        .padding(.bottom, HXSpace.md)
        if hasField {
            BookFittingScroll {
                ScrollView { all }
                    .scrollBounceBehavior(.basedOnSize)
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

/// Where the parts of a page stand, down the page.
struct BookPagePlan: Equatable {
    /// How far the ground fades in over the picture above the words. Less where they climb right under the labels.
    static let wordsFade: ClosedRange<CGFloat> = 28...84
    /// The least room between the labels and words that climb.
    static let clear: CGFloat = 16
    /// On a short phone, words with no foot under them reach over the picture's for this much.
    static let leastWords: CGFloat = 160

    /// The words' room, and what of it they take.
    let words: ClosedRange<CGFloat>
    let fade: CGFloat
    let foot: CGFloat

    /// The most room there can be for the words.
    static func room(height: CGFloat, labels: CGFloat, foot: CGFloat) -> CGFloat { max(0, height - foot - labels - clear) }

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

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 5 else { return }
        let across = ProposedViewSize(width: bounds.width, height: nil)
        let labels = above + subviews[2].sizeThatFits(across).height, foot = below + subviews[4].sizeThatFits(across).height
        let room = BookPagePlan.room(height: bounds.height, labels: labels, foot: foot)
        let natural = min(room, subviews[3].sizeThatFits(ProposedViewSize(width: bounds.width, height: room)).height)
        let plan = BookPagePlan(
            height: bounds.height, labels: labels, pictureFoot: pictureFoot, natural: natural, foot: foot,
            mostFade: mostFade, wordsFillPage: wordsFillPage
        )
        func place(_ index: Int, from y: CGFloat, height: CGFloat?) {
            subviews[index].place(at: CGPoint(x: bounds.minX, y: bounds.minY + y), proposal: ProposedViewSize(width: bounds.width, height: height))
        }
        place(0, from: plan.words.lowerBound - plan.fade, height: plan.fade)
        place(1, from: plan.words.lowerBound, height: bounds.height - plan.words.lowerBound)
        place(2, from: above, height: nil)
        place(3, from: plan.words.lowerBound, height: plan.words.upperBound - plan.words.lowerBound)
        place(4, from: plan.foot, height: nil)
    }
}

extension EnvironmentValues {
    /// The whole page's height for its picture. The keyboard doesn't change it.
    @Entry var bookPageHeight: CGFloat = 0
}

/// Gives a scroll view its content's height, or all there is when that is less.
private struct BookFittingScroll: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let scroll = subviews.first else { return .zero }
        let whole = scroll.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: whole.width, height: min(whole.height, proposal.height ?? .infinity))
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
