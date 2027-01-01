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
    @State private var pens = BookPens()

    /// The tree's foot stands right above the words, so the ground fades in over less of it.
    static let wordsFade: CGFloat = 36

    var body: some View {
        BookNowPage(
            weather: weather, showsTemperature: false, keepsFoot: keepsFoot, wordsFade: Self.wordsFade, least: BookFraming.farRoom,
            microphone: { moment in model.questionDraft.map { BookMicrophone(pen: pens.pen(for: $0), palette: moment.palette) } }, time: time, openMenu: openMenu
        ) { moment, isStirring in
            BookTreePicture(
                askings: heldAskings ?? model.askings, answer: said, moment: moment, lanterns: model.lanternsHung, isTodayLit: model.hangsTodaysLantern, isStirring: isStirring
            )
        } words: { moment in
            let palette = moment.palette, draft = model.questionDraft
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                if let draft, !isNewFollowUp(draft) {
                    if draft.page == .followUp, draft.date == model.date { answer(palette) }
                    ask(draft, palette).transition(.bookInTurn(reduceMotion: reduceMotion))
                } else {
                    answer(palette)
                    Group {
                        if let draft { ask(draft, palette) } else { rest(palette) }
                    }
                    .transition(.bookInTurn(reduceMotion: reduceMotion))
                    BookNoteUntilBegun(draft: draft, saving: model.saving, palette: palette)
                }
            }
            .hxFadesBetweenPlaces(reduceMotion: reduceMotion, value: showing)
        } main: { _ in
            let draft = model.questionDraft
            BookWritingMain(pen: draft.map(pens.pen), turn: turn) {
                if let draft { Task { await model.finish(draft) } }
            }
            // It stays where it is, so it only changes its colors.
            .animation(HXMotion.panel(reduceMotion: reduceMotion), value: showing)
        } choices: { moment in
            BookQuestionChoices(model: model, pens: pens, palette: moment.palette, talk: talk)
        }
        // The whole page moves as one: his answer makes room for the question after it, and a gentler question, which the
        // Mac may serve after a line about something hard, takes the place of the day's.
        .animation(HXMotion.swap(reduceMotion: reduceMotion) ?? HXMotion.changePlaces, value: showing)
        // From here on the picture keeps its size, whatever the Mac serves or he answers.
        .onChange(of: arrival.isUp, initial: true) { _, isUp in heldAskings = isUp ? model.askings : nil }
        .onChange(of: model.date) { heldAskings = model.askings }
        .onDisappear { model.leaveQuestion() }
        .onChange(of: model.questionStage) { before, stage in
            guard before == .waiting, stage == .followUp, let question = model.followUpToSay else { return }
            AccessibilityNotification.Announcement("One more question. \(question)").post()
        }
    }

    /// What he said, and what comes after it. While that is on its way the picture makes room for two lines of it, so that it
    /// changes once.
    private var said: BookTreePicture.Answer? {
        let stage = model.questionStage, words = [model.words(on: .question), model.words(on: .followUp)].filter { !$0.isBlank }
        guard stage != .asking, !words.isEmpty else { return nil }
        let coming = model.card(on: .question)?.followUp ?? "What else would you like to say about that, now that you have begun?"
        return .init(words: words, followUp: stage == .waiting ? coming : stage == .followUp ? model.followUpToSay ?? coming : nil)
    }

    private struct Showing: Equatable {
        let stage: BookModel.QuestionStage
        let question: String?
    }

    private var showing: Showing { Showing(stage: model.questionStage, question: model.card(on: .question)?.question) }

    /// A long question opens at its first line. Once he has begun, what is under his thumb stays there.
    private var keepsFoot: Bool { model.questionStage != .asking || model.questionDraft?.hasBegun == true }

    /// The follow-up, not answered yet.
    private func isNewFollowUp(_ draft: BookModel.Draft) -> Bool {
        draft.page == .followUp && draft.date == model.date && draft.original == ""
    }

    /// A question with its field. The day's own question comes after where he left off.
    private func ask(_ draft: BookModel.Draft, _ palette: BookPalette) -> some View {
        let isToday = draft.date == model.date, isNew = draft.original == ""
        let lead = isToday && isNew && draft.page == .question ? model.lead(over: draft) : nil
        return VStack(alignment: .leading, spacing: HXSpace.md) {
            BookAsking(lead: lead, question: model.asks(draft), palette: palette)
                .id(draft.question)
                .transition(.bookInTurn(reduceMotion: reduceMotion))
            BookUnderQuestion(model: model, pen: pens.pen(for: draft), palette: palette, leastLines: (lead?.quotes?.all.count ?? 0) > 1 ? 1 : 2)
        }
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
                    if model.hasBegunFollowUp { return "\(gone) What you’ve begun after it goes with it." }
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

    /// While a question may still come, that his answer is being read. Then what tomorrow starts from, or that this is all.
    @ViewBuilder
    private func rest(_ palette: BookPalette) -> some View {
        let stage = model.questionStage
        if stage == .waiting {
            Text("Reading it")
                .font(AppFont.display(style: .body, weight: .medium))
                .foregroundStyle(palette.quiet.color())
                .accessibilityLabel("One more question may come")
        } else {
            BookPlainLine(text: stage == .resting && model.hasTheme ? tomorrow : "That’s all on this page.", palette: palette)
        }
        if model.couldNotKeep { BookCouldNotKeep(palette: palette) }
    }

    private var tomorrow: String {
        switch model.steer {
        case nil: "Tomorrow we’ll start from here."
        case .stay: "We’ll stay with this."
        case .somethingElse: "Tomorrow we’ll start on something else."
        }
    }
}

private extension AnyTransition {
    /// What goes is gone before what comes shows, so that one never passes over the other.
    static func bookInTurn(reduceMotion: Bool) -> AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(
                reduceMotion ? HXMotion.crossfade.delay(HXMotion.crossfadeDuration) : HXMotion.reveal(reduceMotion: false, delay: 0.16)
            ),
            removal: .opacity.animation(HXMotion.quickState(reduceMotion: reduceMotion) ?? HXMotion.crossfade)
        )
    }
}

/// What else he can do on the question's page, under the capsule. The theme is his to change once he has answered. It is a
/// view of its own so that only it follows the typing.
private struct BookQuestionChoices: View {
    let model: BookModel
    let pens: BookPens
    let palette: BookPalette
    let talk: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // One row makes way for the next instead of sliding one name over the other.
        ZStack {
            row
                .id(offer)
                .transition(.bookInTurn(reduceMotion: reduceMotion))
        }
    }

    /// Which choices there are.
    private enum Offer: Equatable { case none, cancel, leave, another, rest }

    private var offer: Offer {
        guard let draft = model.questionDraft else { return model.questionStage == .resting ? .rest : .none }
        if draft.date != model.date || draft.original != "" { return .cancel }
        if draft.hasBegun { return .none }
        return draft.page == .followUp ? .leave : model.hasAnotherQuestion ? .another : .none
    }

    private var row: some View {
        BookQuietRow {
            switch offer {
            case .none: EmptyView()
            case .cancel:
                if let draft = model.questionDraft {
                    BookCancel(pen: pens.pen(for: draft), palette: palette) { model.stopWriting(on: draft.page) }
                }
            case .leave: BookQuietButton(name: "Leave it there", palette: palette) { model.letFollowUpBe(true) }
            case .another: BookQuietButton(name: "Ask me another", palette: palette, action: model.askAnother)
            case .rest:
                BookQuietButton(name: "Keep going", palette: palette) { talk(model.keepGoing) }
                BookSteering(model: model, palette: palette)
            }
        }
    }
}

/// Why his answer is still only on the phone, until he begins on what comes after it.
private struct BookNoteUntilBegun: View {
    let draft: BookModel.Draft?
    let saving: BookModel.Saving
    let palette: BookPalette

    var body: some View {
        if draft?.hasBegun != true { BookUnsentNote(saving: saving, palette: palette) }
    }
}

/// What stands under a question, above the microphone and the page's foot. With those, `BookTreePicture.underQuestion` is its height, so
/// that the picture leaves room for it.
struct BookUnderQuestion: View {
    let model: BookModel
    let pen: BookPen
    let palette: BookPalette
    /// One under many of his lines, which need the room.
    var leastLines = 2

    var body: some View {
        BookWriting(
            pen: pen, placeholder: "Say it or type it", palette: palette, leastLines: leastLines,
            from: pen.draft.label(on: model.date), couldNotKeep: model.couldNotKeep
        )
        .id(ObjectIdentifier(pen))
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
            BookQuietButton(name: "Change the theme", palette: palette, isChosen: model.steer == .somethingElse) {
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

    /// More than three lines on a phone at the ordinary text size.
    static func isLong(_ question: String) -> Bool { question.count > 84 }

    var body: some View {
        Text(question)
            .font(Self.isLong(question) ? AppFont.bookLongQuestion : AppFont.bookQuestion)
            .foregroundStyle(palette.question.color())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .bookFirst(isFirst)
    }
}

/// A question under where it starts from. `BookTreePicture` measures it as it stands here.
struct BookAsking: View {
    let lead: BookModel.Lead?
    let question: String
    let palette: BookPalette
    /// VoiceOver starts here, on his lines where they come first.
    var isFirst = true

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.lg) {
            if let lead { BookBefore(lead: lead, palette: palette, isFirst: isFirst) }
            BookAsk(question: question, palette: palette, isFirst: isFirst && lead?.quotes?.all.isEmpty != false)
        }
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
                .padding(.bottom, quotes.count > 1 ? 0 : HXSpace.sm)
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
    /// Those he has tapped to read whole.
    @State private var opened: Set<Int> = []
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Three of them show two lines each, so that what it asks is on the page too. VoiceOver reads them whole.
    private func lines(of place: Int) -> Int? {
        quotes.count < 3 || typeSize.isAccessibilitySize || opened.contains(place) ? nil : 2
    }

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
                        .lineLimit(lines(of: place))
                }
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
                .onTapGesture { if lines(of: place) != nil { opened.insert(place) } }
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
