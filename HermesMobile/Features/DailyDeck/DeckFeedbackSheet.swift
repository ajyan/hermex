import SwiftUI

/// "Not for Me" on one card: say what's off, then skip it or ask for less like it, or
/// keep the card with a different question (the next one the brief wrote, or your own).
/// Skipping hands the feedback back to the stack, which drops the card once the sheet closes.
/// The Us card's sheet is about its question: its own reasons, and More like this, which keeps
/// the card and only records the vote (tapped again, it takes the vote back), beside Less like this.
struct DeckFeedbackSheet: View {
    let card: DeckCard
    let viewModel: DailyDeckViewModel
    let onDismissCard: (DeckFeedback) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reasons: Set<String> = []
    @State private var note = ""

    /// The card's More like this vote, already recorded.
    private var votedMore: Bool { viewModel.answer(for: card)?.feedback?.verdict == .more }

    /// Leaving would throw away a typed note: the sheet asks first.
    private var hasNote: Bool { !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    @State private var confirmsDiscard = false

    /// The card's own paper, which its reason chips wear; a neutral card's are plain, since its amber means waiting on you.
    private var paper: HermexPaper {
        let palette = DeckPalette.of(.card(card), inV2Weekly: viewModel.isSealedWeekly)
        return palette.isNeutralCard ? .plain : palette.colors
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: card.isUs ? "What's off about this question?" : "What's off about this card?")
                        .font(AppFont.headline())
                    FlowRow(spacing: 8) {
                        ForEach(DeckFeedback.reasons(for: card), id: \.id) { reason in
                            chip(reason.id, label: reason.label)
                        }
                    }
                    TextField(text: $note, axis: .vertical) { Text(verbatim: "Anything else? (optional)") }
                        .font(AppFont.body())
                        .lineLimit(1...4)
                        .padding(12)
                        .withDictation($note)
                        .background(Color.hxSurface, in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))

                    VStack(spacing: 0) {
                        DeckQuestionRows(card: card, viewModel: viewModel, closesSheet: !hasNote)
                    }
                    .background(Color.hxSurface, in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { verdictButtons }
                        VStack(spacing: 8) { verdictButtons }
                    }
                }
                .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color.hxCanvas.ignoresSafeArea())
            .hxNavigationTitle(card.isUs ? "This question" : "Not for me")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { if hasNote { confirmsDiscard = true } else { dismiss() } } label: { Text(verbatim: "Cancel") }
                }
            }
            .confirmationDialog(Text(verbatim: "Discard your note?"), isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button(role: .destructive) { dismiss() } label: { Text(verbatim: "Discard note") }
                Button(role: .cancel) {} label: { Text(verbatim: "Keep editing") }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(hasNote)
    }

    @ViewBuilder
    private var verdictButtons: some View {
        Button { send(.skip) } label: { Text(verbatim: "Skip card") }
            .buttonStyle(.hxSecondary)
        if card.isUs {
            // Two opposite votes on its question, so neither leads; a recorded More like this shows chosen
            // and, tapped again, is taken back with the sheet left open.
            Button {
                if votedMore { viewModel.vote(card, feedback: nil) } else { send(.more) }
            } label: {
                Label { Text(verbatim: "More like this") } icon: { Image(systemName: votedMore ? "checkmark" : "hand.thumbsup") }
            }
            .buttonStyle(votedMore ? .hxPrimary : .hxSecondary)
            .accessibilityAddTraits(votedMore ? .isSelected : [])
            .accessibilityHint(votedMore ? Text(verbatim: "Takes back your vote") : Text(verbatim: "Keeps the card"))
            Button { send(.less) } label: { Text(verbatim: "Less like this") }
                .buttonStyle(.hxSecondary)
        } else {
            Button { send(.less) } label: { Text(verbatim: "Less like this") }
                .buttonStyle(.hxPrimary)
        }
    }

    private func send(_ verdict: DeckFeedback.Verdict) {
        let ordered = DeckFeedback.reasons(for: card).map(\.id).filter(reasons.contains)
        // The reasons say what's off, so a More like this vote carries only the note. An Us vote names the
        // question it was about, the swapped-in one when he swapped. It travels only in the deck's answers,
        // never to the feedback inbox.
        onDismissCard(DeckFeedback(verdict: verdict, reasons: verdict == .more ? [] : ordered, note: note,
                                   question: card.isUs ? viewModel.question(for: card) : nil))
    }

    /// A reason as the card's chip; a chosen one carries a check.
    private func chip(_ id: String, label: String) -> some View {
        let isSelected = reasons.contains(id)
        return Button {
            if isSelected { reasons.remove(id) } else { reasons.insert(id) }
        } label: {
            HXChip(paper: paper, symbol: isSelected ? "checkmark" : nil, label: label)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.row))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// "Regenerate question" (when the brief wrote more than one) and "Ask my own question", as rows for the
/// sheet that holds them: "Not for me", and Send feedback, which a swipe up on any writing card opens.
/// Either one closes the sheet, so the new question is the next thing he sees; with a note typed in the
/// sheet it stays open and shows the new question here instead, so the note is never lost.
struct DeckQuestionRows: View {
    let card: DeckCard
    let viewModel: DailyDeckViewModel
    /// Inside a List, which draws its own dividers and insets.
    var inList = false
    var closesSheet = true

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAskingOwn = false
    @State private var ownQuestion = ""
    /// Swapped with the sheet left open: the question now on the card shows over the rows.
    @State private var showsSwapped = false

    var body: some View {
        if showsSwapped, let question = viewModel.question(for: card) {
            Text(verbatim: question)
                .font(AppFont.subheadline())
                .foregroundStyle(.hxSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, inList ? 0 : HXSpace.md)
                .padding(.vertical, HXSpace.sm)
        }
        if !card.altQuestions.isEmpty {
            row("Regenerate question", systemImage: "arrow.triangle.2.circlepath") {
                withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) {
                    viewModel.regenerateQuestion(for: card)
                }
                swapped()
            }
            if !inList { HXRowDivider() }
        }
        row("Ask my own question", systemImage: "pencil") {
            ownQuestion = viewModel.question(for: card) ?? ""
            isAskingOwn = true
        }
        .alert(Text(verbatim: "Your question"), isPresented: $isAskingOwn) {
            TextField(text: $ownQuestion) { Text(verbatim: "What do you want to answer?") }
            Button(role: .cancel) {} label: { Text(verbatim: "Cancel") }
            Button {
                viewModel.setOwnQuestion(ownQuestion, for: card)
                swapped()
            } label: { Text(verbatim: "Use it") }
        } message: {
            Text(verbatim: "It replaces this card's question and is filed with your answer.")
        }
    }

    /// The same rows, leaving the sheet open after a swap when `keeps`.
    func keepingSheet(_ keeps: Bool) -> Self {
        var rows = self
        rows.closesSheet = !keeps
        return rows
    }

    private func swapped() {
        if closesSheet { dismiss() } else { showsSwapped = true }
    }

    private func row(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { Text(verbatim: title) } icon: { Image(systemName: systemImage) }
                .font(AppFont.body())
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, inList ? 0 : 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.row))
        .foregroundStyle(Color.accentColor)
    }
}
