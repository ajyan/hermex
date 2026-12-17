import SwiftUI

/// Where you are in the deck and what is answered (DESIGN.md § Screens, The deck): one pip per
/// page under the header. The page on top is a short bar in its card's ink, an answered page a
/// filled dot, and the rest hairline dots. It is a picture of the header's "3 of 10", so
/// VoiceOver skips it. Equal while its pips, the page on top and the ink are, so it is drawn again only
/// when one of them changes (use it `.equatable()`).
struct DeckProgressPips: View, Equatable {
    struct Pip: Identifiable, Equatable {
        let id: String
        let isAnswered: Bool
    }

    let pips: [Pip]
    let index: Int
    /// The ink of the card on top.
    let ink: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let dot: CGFloat = 6
    private static let bar: CGFloat = 18

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pips == rhs.pips && lhs.index == rhs.index && lhs.ink == rhs.ink
    }

    var body: some View {
        HStack(spacing: HXSpace.xs) {
            ForEach(Array(pips.enumerated()), id: \.element.id) { position, pip in
                Capsule()
                    .fill(fill(pip, isCurrent: position == index))
                    .frame(width: position == index ? Self.bar : Self.dot, height: Self.dot)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: HXSpace.md)
        .animation(HXMotion.swap(reduceMotion: reduceMotion), value: index)
        .animation(HXMotion.pop(reduceMotion: reduceMotion), value: pips)
        .accessibilityHidden(true)
    }

    private func fill(_ pip: Pip, isCurrent: Bool) -> Color {
        if isCurrent { return ink }
        return pip.isAnswered ? Color.hxTextSecondary : Color.hxSeparator
    }
}

extension DailyDeckViewModel {
    /// One pip per visible page: answered once any card on the page has an answer (the follow-ups
    /// share one page, and choosing any of them is having been there).
    var progressPips: [DeckProgressPips.Pip] {
        visiblePages.map { page in
            let cards: [DeckCard]
            switch page {
            case .card(let card): cards = [card]
            case .followUps(let all): cards = all
            }
            let isAnswered = cards.contains { answers[$0.id]?.isAnswer(for: $0) == true }
            return DeckProgressPips.Pip(id: page.id, isAnswered: isAnswered)
        }
    }
}
