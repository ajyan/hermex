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

/// A page's shape: a picture above that fades into the ground, labels over it, and words at the foot
/// (DESIGN.md § The book, Pages). Longer words climb over the picture, and scroll once they reach `top`.
struct BookPageLayout<Picture: View, Top: View, Words: View>: View {
    let palette: BookPalette
    /// The page has a field. The words then keep one place to scroll in: a second one would drop the keyboard and
    /// the microphone as they grow.
    var hasField = false
    /// When the words outgrow the page and change, their foot stays where it is instead of their top.
    var keepsFoot = false
    /// How much of the picture's foot fades into the ground, in the picture's points.
    var pictureFade: CGFloat = 160
    /// The words stand right under the picture, not at the page's foot, and scroll there.
    var wordsFollowPicture = false
    /// Each part takes the page's points for one of the picture's.
    @ViewBuilder let picture: (_ scale: CGFloat) -> Picture
    @ViewBuilder let top: (_ scale: CGFloat) -> Top
    @ViewBuilder let words: (_ scale: CGFloat) -> Words

    @Environment(\.bookTouch) private var touch
    @Environment(\.bookArrival) private var arrival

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
                    .overlay(alignment: .bottom) { fade(height: pictureFade * scale) }
                    .frame(width: width, height: BookArt.size.height * scale)
                VStack(spacing: 0) {
                    top(scale)
                        .padding(.top, proxy.safeAreaInsets.top)
                    Spacer(minLength: 0)
                    foot(scale)
                        .frame(height: wordsFollowPicture ? max(Self.leastWords, height - BookArt.size.height * scale - proxy.safeAreaInsets.bottom) : nil, alignment: .top)
                        .layoutPriority(1)
                    .padding(.bottom, proxy.safeAreaInsets.bottom)
                    .background(alignment: .top) {
                        VStack(spacing: 0) {
                            fade(height: Self.wordsFade)
                            palette.ground.color()
                        }
                        .padding(.top, -Self.wordsFade)
                        // The picture above is still his to touch.
                        .allowsHitTesting(false)
                    }
                    .padding(.top, Self.wordsFade)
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

    @ViewBuilder
    private func foot(_ scale: CGFloat) -> some View {
        if hasField {
            BookFittingScroll {
                ScrollView { words(scale) }
                .scrollBounceBehavior(.basedOnSize)
                .defaultScrollAnchor(keepsFoot ? .bottom : nil, for: .sizeChanges)
            }
        } else {
            ViewThatFits(in: .vertical) {
                words(scale)
                ScrollView { words(scale) }
            }
        }
    }

    /// On a short phone the words under the picture reach a little over its foot.
    private static var leastWords: CGFloat { 160 }

    /// How far the ground reaches over the picture above the words.
    private static var wordsFade: CGFloat { 28 }

    private func fade(height: CGFloat) -> some View {
        LinearGradient(
            stops: [.init(color: palette.ground.color(0), location: 0), .init(color: palette.ground.color(), location: 0.88)],
            startPoint: .top, endPoint: .bottom
        )
        .frame(height: height)
        .allowsHitTesting(false)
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
