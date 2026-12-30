import SwiftUI

/// The book's pages.
enum BookPageKind {
    case opening, question, us, letter, close, oneLine
}

/// One page in the book's order (`BookView.pages`).
struct BookPage {
    let kind: BookPageKind
    let content: AnyView

    init(_ kind: BookPageKind, @ViewBuilder content: () -> some View) {
        self.kind = kind
        self.content = AnyView(content())
    }
}

/// A page's shape: a picture above that fades into the ground, labels over it, and words at the foot
/// (DESIGN.md § The book, Pages). Longer words climb over the picture, and scroll once they reach `top`.
struct BookPageLayout<Picture: View, Top: View, Words: View>: View {
    let palette: BookPalette
    /// Each part takes the page's points for one of the picture's.
    @ViewBuilder let picture: (_ scale: CGFloat) -> Picture
    @ViewBuilder let top: (_ scale: CGFloat) -> Top
    @ViewBuilder let words: (_ scale: CGFloat) -> Words

    var body: some View {
        GeometryReader { proxy in
            // On a wide screen the page stays page-shaped, in the middle.
            let height = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            let width = min(proxy.size.width, height * 0.75)
            let scale = width / BookArt.size.width
            ZStack(alignment: .top) {
                picture(scale)
                    .overlay(alignment: .bottom) { fade(height: 160 * scale) }
                    .frame(width: width, height: BookArt.size.height * scale)
                VStack(spacing: 0) {
                    top(scale)
                        .padding(.top, proxy.safeAreaInsets.top)
                    Spacer(minLength: 0)
                    ViewThatFits(in: .vertical) {
                        words(scale)
                        ScrollView { words(scale) }
                    }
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
    }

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
