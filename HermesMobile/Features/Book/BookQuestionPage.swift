import SwiftUI

/// One question, close on the tree. Once he has answered, his words stay, one follow-up may come, and then the page
/// rests.
struct BookQuestionPage: View {
    let model: BookModel
    let weather: BookWeatherModel
    let time: () -> Date
    let openMenu: () -> Void
    let turn: () -> Void
    let talk: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.bookArrival) private var arrival
    @State private var heldAskings: [BookModel.Asking]?

    var body: some View {
        BookNowPage(weather: weather, showsTemperature: false, keepsFoot: keepsFoot, time: time, openMenu: openMenu) { moment, isStirring in
            BookTreePicture(
                askings: heldAskings ?? model.askings, moment: moment, lanterns: model.lanternsHung, isTodayLit: model.hangsTodaysLantern, isStirring: isStirring
            )
        } words: { moment in
            let palette = moment.palette, draft = model.questionDraft
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                if let draft, !isNewFollowUp(draft) {
                    if draft.page == .followUp, draft.date == model.date { answer(palette) }
                    ask(draft, palette)
                } else {
                    answer(palette)
                    if let draft { field(draft, palette) } else { rest(palette) }
                    BookWhileEmpty(draft: draft) { foot(palette) }
                }
            }
        }
        // The whole page moves as one: his answer makes room for the question after it, and a gentler question, which the
        // Mac may serve after a line about something hard, takes the place of the day's.
        .animation(HXMotion.swap(reduceMotion: reduceMotion), value: Showing(stage: model.questionStage, question: model.card(on: .question)?.question))
        // From here on the picture keeps its size, whatever the Mac serves or he answers.
        .onChange(of: arrival.isUp, initial: true) { _, isUp in heldAskings = isUp ? model.askings : nil }
        .onChange(of: model.date) { heldAskings = model.askings }
        .onDisappear { model.leaveQuestion() }
        .onChange(of: model.questionStage) { before, stage in
            guard before == .waiting, stage == .followUp, let question = model.followUpToSay else { return }
            AccessibilityNotification.Announcement("One more question. \(question)").post()
        }
    }

    private struct Showing: Equatable {
        let stage: BookModel.QuestionStage
        let question: String?
    }

    /// A long question opens at its first line. Once he has begun, what is under his thumb stays there.
    private var keepsFoot: Bool { model.questionStage != .asking || model.questionDraft?.hasBegun == true }

    /// The follow-up, not answered yet.
    private func isNewFollowUp(_ draft: BookModel.Draft) -> Bool {
        draft.page == .followUp && draft.date == model.date && draft.original == ""
    }

    /// The same from his answer until he turns the page. The follow-up can come while his thumb is on its way here, so
    /// what is under it neither moves nor becomes something else.
    private func foot(_ palette: BookPalette) -> some View {
        let stage = model.questionStage
        return VStack(alignment: .leading, spacing: HXSpace.sm) {
            BookUnsentNote(saving: model.saving, palette: palette)
            // Quieter while the follow-up asks: that has Done. It keeps its size and place.
            Button("Turn the page", action: turn)
                .buttonStyle(stage == .followUp ? .hxSecondary(.large) : .hxPrimary(.large))
                .multilineTextAlignment(.center)
                .padding(.top, HXSpace.sm)
            if stage != .asking {
                ZStack(alignment: .top) {
                    BookQuietRow {
                        BookQuietButton(name: "Keep going", palette: palette) { talk(model.keepGoing) }
                        BookSteering(model: model, palette: palette)
                    }
                    .bookShown(stage == .resting)
                    BookQuietRow {
                        BookQuietButton(name: "Leave it there", palette: palette) { model.letFollowUpBe(true) }
                    }
                    .bookShown(stage == .followUp)
                }
            }
        }
    }

    /// A question with its field. The day's own question comes after where he left off.
    private func ask(_ draft: BookModel.Draft, _ palette: BookPalette) -> some View {
        let isToday = draft.date == model.date, isNew = draft.original == ""
        let lead = isToday && isNew && draft.page == .question ? model.lead(over: draft) : nil
        let startsWithQuotes = lead?.quotes?.all.isEmpty == false
        return VStack(alignment: .leading, spacing: HXSpace.sm) {
            if let lead { BookBefore(lead: lead, palette: palette) }
            field(draft, palette, isFirst: !startsWithQuotes)
        }
    }

    @ViewBuilder
    private func field(_ draft: BookModel.Draft, _ palette: BookPalette, isFirst: Bool = true) -> some View {
        BookAsk(question: model.asks(draft), palette: palette, isFirst: isFirst)
            .id(draft.question)
            .transition(.bookInTurn(reduceMotion: reduceMotion))
        BookUnderQuestion(model: model, draft: draft, palette: palette, turn: turn)
            .transition(.bookInTurn(reduceMotion: reduceMotion))
    }

    /// What he said, both parts of it.
    @ViewBuilder
    private func answer(_ palette: BookPalette) -> some View {
        let first = model.words(on: .question), second = model.words(on: .followUp)
        if !first.isBlank {
            BookKeptWords(
                text: first, name: "answer", isFirst: model.questionDraft == nil, palette: palette,
                leftAsItIs: model.leftAsItIs("question"), again: model.leftFollowUp == nil ? nil : { model.letFollowUpBe(false) },
                edit: { model.write(on: .question) }, delete: { Task { await model.takeBack(.question) } },
                deleting: {
                    let gone = "It goes from your journal too, unless you changed it on your Mac."
                    if model.hasBegunFollowUp { return "\(gone) What you've begun after it goes with it." }
                    return second.isBlank ? nil : "\(gone) The answer after it goes the same way."
                }
            )
        }
        if !second.isBlank {
            BookKeptWords(
                text: second, name: "answer", palette: palette, leftAsItIs: model.leftAsItIs("followUp"),
                edit: { model.write(on: .followUp) },
                delete: { Task { await model.takeBack(.followUp) } }
            )
        }
    }

    /// While a question may still come, a still "…". Then what tomorrow starts from, or that this is all.
    @ViewBuilder
    private func rest(_ palette: BookPalette) -> some View {
        let stage = model.questionStage
        if stage == .waiting {
            Text(verbatim: "…")
                .font(AppFont.display(style: .body, weight: .medium))
                .foregroundStyle(palette.quiet.color())
                .accessibilityLabel("One more question may come")
        } else {
            BookPlainLine(text: stage == .resting && model.hasTheme ? tomorrow : "That's all on this page.", palette: palette)
        }
        if model.couldNotKeep { BookCouldNotKeep(palette: palette) }
    }

    private var tomorrow: String {
        switch model.steer {
        case nil: "Tomorrow we'll start from here."
        case .stay: "We'll stay with this."
        case .somethingElse: "Tomorrow we'll start on something else."
        }
    }
}

private extension AnyTransition {
    /// What goes is gone before what comes shows, so that one never passes over the other. Under Reduce Motion they crossfade.
    static func bookInTurn(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity.animation(HXMotion.panel(reduceMotion: true)) }
        return .asymmetric(
            insertion: .opacity.animation(HXMotion.reveal(reduceMotion: false, delay: 0.16)),
            removal: .opacity.animation(HXMotion.quickState(reduceMotion: false))
        )
    }
}

/// What stands under a question: the field and, while the day's own question has no answer, what else he can do.
/// `BookTreePicture.underQuestion` is its height, so that the picture leaves room for it.
struct BookUnderQuestion: View {
    let model: BookModel
    let draft: BookModel.Draft
    let palette: BookPalette
    let turn: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isPlain = draft.date == model.date && draft.original == ""
        BookWriting(
            draft: draft, placeholder: "Say it or type it", palette: palette, from: draft.label(on: model.date),
            couldNotKeep: model.couldNotKeep, cancel: isPlain ? nil : { model.stopWriting(on: draft.page) },
            done: { Task { await model.finish(draft) } }
        )
        .id(ObjectIdentifier(draft))
        if isPlain, draft.page == .question {
            BookWhileEmpty(draft: draft) {
                BookQuietRow {
                    if model.hasAnotherQuestion {
                        BookQuietButton(name: "Ask me another", palette: palette, action: model.askAnother)
                    }
                    BookQuietButton(name: "Turn the page", palette: palette, action: turn)
                }
                // With one choice less, the row makes way for the next instead of sliding one name over the other.
                .id(model.hasAnotherQuestion)
                .transition(.bookInTurn(reduceMotion: reduceMotion))
                if model.hasTheme { BookQuietRow { BookSteering(model: model, palette: palette) } }
            }
        }
    }
}

/// Whether tomorrow goes on from here.
private struct BookSteering: View {
    let model: BookModel
    let palette: BookPalette

    var body: some View {
        if model.hasTheme {
            if model.canStay {
                BookQuietButton(name: "Stay with it", palette: palette, isChosen: model.steer == .stay) {
                    Task { await model.steer(.stay) }
                }
            }
            BookQuietButton(name: "Something else", palette: palette, isChosen: model.steer == .somethingElse) {
                Task { await model.steer(.somethingElse) }
            }
        }
    }
}

/// A plain sentence of the book's own.
struct BookPlainLine: View {
    let text: String
    let palette: BookPalette

    var body: some View {
        Text(text)
            .font(AppFont.display(style: .body, weight: .medium))
            .foregroundStyle(palette.text.color())
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What a page asks, as its heading.
struct BookAsk: View {
    let question: String
    let palette: BookPalette
    /// VoiceOver starts here. Not where his lines come before it.
    var isFirst = true

    var body: some View {
        Text(question)
            .font(AppFont.bookQuestion)
            .foregroundStyle(palette.question.color())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .bookFirst(isFirst)
    }
}

/// What stands above the question: his own lines, or else the book's sentence.
struct BookBefore: View {
    let lead: BookModel.Lead
    let palette: BookPalette
    var isFirst = true

    var body: some View {
        if let quotes = lead.quotes?.all, !quotes.isEmpty {
            BookQuotes(quotes: quotes, palette: palette, isFirst: isFirst)
                .padding(.bottom, HXSpace.lg)
        } else {
            BookLead(text: lead.text, said: lead.said, palette: palette)
        }
    }
}

/// What the question starts from: his own lines, oldest first, each under its day. VoiceOver reads a day with its line.
struct BookQuotes: View {
    let quotes: [BookToday.Card.Quote]
    let palette: BookPalette
    /// VoiceOver starts on the first line.
    var isFirst = true

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.lg) {
            ForEach(Array(quotes.enumerated()), id: \.offset) { place, quote in
                VStack(alignment: .leading, spacing: HXSpace.xxs) {
                    if let label = quote.label {
                        Text(label)
                            .font(AppFont.display(style: .footnote))
                            .foregroundStyle(palette.quiet.color())
                    }
                    Text(quote.text)
                        .bookHisWords()
                        .foregroundStyle(palette.text.color())
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .bookFirst(isFirst && place == 0)
            }
        }
    }
}

/// Where he left off: the book's sentence, with the words it quotes from him set as his.
struct BookLead: View {
    let text: String
    /// His sentences, as he wrote them.
    let said: [String]
    let palette: BookPalette
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 18

    var body: some View {
        Text(styled)
            .font(AppFont.display(style: .body, weight: .medium))
            .foregroundStyle(palette.text.color())
            .fixedSize(horizontal: false, vertical: true)
    }

    private var styled: AttributedString {
        var styled = AttributedString(), end = text.startIndex
        for words in Self.hisWords(in: text, said: said) {
            styled += AttributedString(text[end..<words.lowerBound])
            var his = AttributedString(text[words])
            his.font = AppFont.serif(points: size)
            styled += his
            end = words.upperBound
        }
        return styled + AttributedString(text[end...])
    }

    /// The quoted parts of a lead that are his. A quoted title is the book's.
    static func hisWords(in lead: String, said: [String]) -> [Range<String.Index>] {
        lead.ranges(of: /“[^”]+”/).filter { range in
            let words = lead[range].trimmingCharacters(in: CharacterSet(charactersIn: "“”.").union(.whitespaces))
            return said.contains { $0.contains(words) }
        }
    }
}
