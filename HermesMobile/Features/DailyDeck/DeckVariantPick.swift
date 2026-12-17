import SwiftUI

/// The close card's "Which reads better?": the day's variant card written two ways, one above the other from where
/// they differ (`DeckVariant.previews`), with no labels saying which is which. One tap picks a face, again clears it;
/// the pick is filed with the answers for the vault's style learner (`DailyDeckViewModel.choose`).
struct DeckVariantPick: View {
    let card: DeckCard
    let viewModel: DailyDeckViewModel
    let palette: DeckPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Taps on a face that changed the pick. The deck's signals also change when a deck is read or another
    /// opens, so the tick and the border's motion follow this and not them.
    @State private var picks = 0

    var body: some View {
        if let variant = card.variant {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: "Which reads better?")
                    .font(AppFont.headline())
                    .foregroundStyle(Color.hxTextPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: card.title ?? "Today's card, written two ways")
                    .font(AppFont.footnote())
                    .foregroundStyle(Color.hxTextSecondary)
                let previews = variant.previews
                let wholeQuestions = variant.a.question != nil && variant.b.question != nil
                faceButton("a", previews.a, wholeQuestions)
                faceButton("b", previews.b, wholeQuestions)
                if viewModel.signals.pick?.card == card.id, !viewModel.isFiled || viewModel.hasChanges {
                    Text(verbatim: "Tap your pick again to clear it.")
                        .font(AppFont.footnote())
                        .foregroundStyle(Color.hxTextSecondary)
                }
            }
            // The pick's border and the hint under the faces change together; the tick answers the pick.
            .animation(HXMotion.quickState(reduceMotion: reduceMotion), value: picks)
            .hxSensoryFeedback(.selection, trigger: picks)
        }
    }

    /// `whole`: two questions, shown in full at any length; a card face stops at 6 lines.
    private func faceButton(_ id: String, _ preview: String, _ whole: Bool) -> some View {
        let isPicked = viewModel.signals.pick == DeckPick(card: card.id, chose: id)
        return Button {
            let before = viewModel.signals.pick
            viewModel.choose(id, on: card)
            if viewModel.signals.pick != before { picks += 1 }
        } label: {
            Text(verbatim: preview)
                .font(AppFont.body())
                .foregroundStyle(Color.hxTextPrimary)
                .lineLimit(whole ? nil : 6)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.hxSurface, in: RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous)
                        .strokeBorder(isPicked ? palette.ink : palette.edge, lineWidth: isPicked ? 2 : 0.5)
                }
        }
        .buttonStyle(.hxPress(.card))
        .accessibilityLabel(Text(verbatim: "Version \(id == "a" ? 1 : 2): \(preview)"))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}
