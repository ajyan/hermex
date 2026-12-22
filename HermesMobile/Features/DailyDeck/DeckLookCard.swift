import SwiftUI

/// A second look's fixed words and the lines it offers (wire `look`, vault `tools/second_look.py`).
struct DeckLook: Decodable, Equatable {
    /// "What's on your mind?"
    let ask: String
    /// Up to two of his own recent lines, word for word, each with its day.
    let lines: [DeckThread.Line]
    /// "How would you tell it now?"
    let retell: String

    private enum CodingKeys: String, CodingKey { case ask, lines, retell }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func words(_ key: CodingKeys, or fallback: String) -> String {
            guard let text = try? c.decodeIfPresent(String.self, forKey: key),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return fallback }
            return text
        }
        ask = words(.ask, or: "What's on your mind?")
        lines = ((try? c.decodeIfPresent([Lossy<DeckThread.Line>].self, forKey: .lines)) ?? []).compactMap(\.value)
            .filter { !$0.quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        retell = words(.retell, or: "How would you tell it now?")
    }
}

/// The three steps of a second look, in order. The situation and the retelling are the answer's `notes`
/// ("situation", "now"), and the reply to the card's question is its `text`.
enum DeckLookStep: CaseIterable {
    case situation, question, retelling

    static let situationKey = "situation"
    static let retellingKey = "now"

    /// What he wrote for this step; nil when it's empty.
    func words(in answer: DeckAnswer?) -> String? {
        let said = switch self {
        case .situation: answer?.notes?[Self.situationKey]
        case .question: answer?.text
        case .retelling: answer?.notes?[Self.retellingKey]
        }
        guard let said, !said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return said
    }

    /// The step waiting for him: the first one with nothing written; nil once all three are.
    static func current(_ answer: DeckAnswer?) -> DeckLookStep? {
        allCases.first { $0.words(in: answer) == nil }
    }

    var target: ReflectionTarget {
        switch self {
        case .situation: .situation
        case .question: .text
        case .retelling: .retelling
        }
    }

    /// The foot button while this step waits.
    func invitation(offersLines: Bool) -> String {
        switch self {
        case .situation: offersLines ? "Write something else" : "Write it down"
        case .question: "Answer it"
        case .retelling: "Tell it again"
        }
    }
}

/// The second look (a Looking back card with `look`): what's on his mind (one of his own recent lines, or his
/// words), one direct question about it, then the situation told again. One step asks at a time, from the card's
/// foot; what he wrote stays above it, each under its question, and a tap edits it. The retelling, the point of
/// the card, sits on the wash with the answer's seal.
struct DeckLookCard: View {
    let card: DeckCard
    let look: DeckLook
    let palette: DeckPalette
    let viewModel: DailyDeckViewModel
    /// Opens the writing sheet for a step.
    let write: (ReflectionTarget) -> Void

    @Environment(\.deckSwipeGuard) private var swipeGuard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let answer = viewModel.shownAnswer(for: card)
        let current = DeckLookStep.current(answer)
        VStack(alignment: .leading, spacing: HXSpace.md) {
            DeckKindLabel(symbol: palette.symbol, text: card.kindLabel(palette), ink: palette.secondaryInk)
            VStack(alignment: .leading, spacing: HXSpace.xl) {
                ForEach(DeckLookStep.allCases, id: \.self) { step in
                    if let words = step.words(in: answer) {
                        written(step, words)
                    } else if step == current {
                        ask(step)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(HXMotion.swap(reduceMotion: reduceMotion), value: current)
        .preference(key: DeckFootInvitationKey.self, value: current?.invitation(offersLines: !look.lines.isEmpty))
    }

    private func question(_ step: DeckLookStep) -> String {
        switch step {
        case .situation: look.ask
        case .question: viewModel.question(for: card) ?? ""
        case .retelling: look.retell
        }
    }

    /// The step waiting for him: its question as the card's title, and at the start his own lines to pick from.
    private func ask(_ step: DeckLookStep) -> some View {
        let title = question(step)
        return VStack(alignment: .leading, spacing: HXSpace.lg) {
            Text(verbatim: title)
                .font(AppFont.display(style: .title2, weight: .semibold))
                .foregroundStyle(palette.headline(for: title))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .id(title)
                .accessibilityAddTraits(.isHeader)
            if step == .situation, !look.lines.isEmpty {
                VStack(alignment: .leading, spacing: HXSpace.sm) {
                    Text(verbatim: "Pick one you wrote")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(palette.secondaryInk)
                    ForEach(look.lines, id: \.self) { line in offered(line) }
                }
            }
        }
        .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
    }

    /// One of his recent lines: a tap makes it the situation.
    private func offered(_ line: DeckThread.Line) -> some View {
        Button {
            guard swipeGuard.allowsTap() else { return }
            viewModel.setNote(DeckLookStep.situationKey, line.quote, for: card)
        } label: {
            VStack(alignment: .leading, spacing: HXSpace.xs) {
                Text(verbatim: line.quote)
                    .font(AppFont.serif(style: .body))
                    .lineSpacing(3)
                    .foregroundStyle(Color.hxTextPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let at = line.at, !at.isEmpty {
                    Text(verbatim: at)
                        .font(AppFont.footnote())
                        .foregroundStyle(palette.secondaryInk)
                }
            }
            .padding(HXSpace.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.colors.wash, in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
        }
        .buttonStyle(.hxPress(.card))
        .accessibilityHint(Text(verbatim: "Looks at this one again"))
    }

    /// A step he has written: its question small, his words in the serif; a tap edits them.
    private func written(_ step: DeckLookStep, _ words: String) -> some View {
        let isRetelling = step == .retelling
        return Button { write(step.target) } label: {
            VStack(alignment: .leading, spacing: HXSpace.xs) {
                HStack(alignment: .firstTextBaseline, spacing: HXSpace.sm) {
                    Text(verbatim: question(step))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if isRetelling {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(palette.ink)
                            .hxIgnites(fresh: viewModel.landing.isFresh(for: card.id), delay: HXMotion.lightStagger,
                                       again: viewModel.landing.perCard[card.id] ?? 0)
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: "pencil").accessibilityHidden(true)
                    }
                }
                .font(AppFont.footnote(weight: .semibold))
                .foregroundStyle(palette.secondaryInk)
                Text(verbatim: words)
                    .font(AppFont.serif(style: .body))
                    .lineSpacing(3)
                    .foregroundStyle(Color.hxTextPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(isRetelling ? HXSpace.lg : 0)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(isRetelling ? palette.colors.wash : Color.clear,
                        in: RoundedRectangle(cornerRadius: HXRadius.md, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.hxPress(.card))
        .accessibilityLabel(Text(verbatim: "\(question(step)) \(words)"))
        .accessibilityHint(Text(verbatim: "Edits what you wrote"))
        .transition(HXMotion.replaceTransition(reduceMotion: reduceMotion))
    }
}
