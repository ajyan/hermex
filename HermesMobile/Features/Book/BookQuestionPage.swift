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

    var body: some View {
        BookNowPage(
            weather: weather, scene: .tree, lanterns: model.lanterns, isTodayLit: model.isLit, showsTemperature: false,
            time: time, openMenu: openMenu
        ) { moment in
            let palette = moment.palette
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                if let draft = model.questionDraft {
                    if draft.page == .followUp, draft.date == model.date { answer(palette) }
                    ask(draft, palette)
                } else {
                    answer(palette)
                    if model.questionStage == .waiting {
                        Text(verbatim: "…")
                            .font(AppFont.display(style: .body, weight: .medium))
                            .foregroundStyle(palette.quiet.color())
                            .accessibilityLabel("One more question may come")
                    } else {
                        rest(palette)
                    }
                    if model.couldNotKeep { BookCouldNotKeep(palette: palette) }
                    BookUnsentNote(saving: model.saving, palette: palette)
                    Button("Turn the page", action: turn)
                        .buttonStyle(.hxPrimary(.large))
                        .multilineTextAlignment(.center)
                        .padding(.top, HXSpace.sm)
                    if model.questionStage == .resting {
                        BookQuietRow {
                            BookQuietButton(name: "Keep going", palette: palette) { talk(model.keepGoing) }
                            steering(palette)
                        }
                    }
                }
            }
        }
        .onDisappear { model.leaveQuestion() }
    }

    /// A question with its field. The day's own question comes after where he left off.
    private func ask(_ draft: BookModel.Draft, _ palette: BookPalette) -> some View {
        let isToday = draft.date == model.date, isNew = draft.original == ""
        return VStack(alignment: .leading, spacing: HXSpace.sm) {
            if isToday, isNew, draft.page == .question, let card = model.card(on: .question), let lead = card.lead, !lead.isBlank {
                BookLead(text: lead, said: (card.said ?? []).compactMap(\.quote), palette: palette)
            }
            BookAsk(question: draft.question ?? "", palette: palette)
            BookWriting(
                draft: draft, placeholder: "Say it or type it", palette: palette, from: draft.label(on: model.date),
                couldNotKeep: model.couldNotKeep, cancel: isToday && isNew ? nil : { model.stopWriting(on: draft.page) },
                done: { Task { await model.finish(draft) } }
            )
            .id(ObjectIdentifier(draft))
            if isToday, isNew {
                BookWhileEmpty(draft: draft) {
                    if draft.page == .followUp {
                        BookQuietRow {
                            BookQuietButton(name: "Leave it there", palette: palette) { model.letFollowUpBe(true) }
                            BookQuietButton(name: "Turn the page", palette: palette, action: turn)
                        }
                    } else {
                        BookQuietRow {
                            if model.hasAnotherQuestion {
                                BookQuietButton(name: "Ask me another", palette: palette, action: model.askAnother)
                            }
                            BookQuietButton(name: "Turn the page", palette: palette, action: turn)
                        }
                        if model.hasTheme { BookQuietRow { steering(palette) } }
                    }
                }
            }
        }
    }

    /// What he said, both parts of it.
    @ViewBuilder
    private func answer(_ palette: BookPalette) -> some View {
        let first = model.words(on: .question), second = model.words(on: .followUp)
        if !first.isBlank {
            BookKeptWords(
                text: first, name: "answer", palette: palette, again: model.leftFollowUp == nil ? nil : { model.letFollowUpBe(false) },
                edit: { model.write(on: .question) }, delete: { Task { await model.takeBack(.question) } },
                deleting: second.isBlank ? nil : "It goes from your journal too, with the answer after it."
            )
        }
        if !second.isBlank {
            BookKeptWords(
                text: second, name: "answer", palette: palette, edit: { model.write(on: .followUp) },
                delete: { Task { await model.takeBack(.followUp) } }
            )
        }
    }

    @ViewBuilder
    private func rest(_ palette: BookPalette) -> some View {
        if model.hasTheme {
            Text(tomorrow)
                .font(AppFont.display(style: .body, weight: .medium))
                .foregroundStyle(palette.text.color())
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var tomorrow: String {
        switch model.steer {
        case nil: "Tomorrow we'll start from here."
        case .stay: "We'll stay with this."
        case .somethingElse: "Tomorrow we'll start on something else."
        }
    }

    @ViewBuilder
    private func steering(_ palette: BookPalette) -> some View {
        if model.hasTheme {
            BookQuietButton(name: "Stay with it", palette: palette, isChosen: model.steer == .stay) {
                Task { await model.steer(.stay) }
            }
            BookQuietButton(name: "Something else", palette: palette, isChosen: model.steer == .somethingElse) {
                Task { await model.steer(.somethingElse) }
            }
        }
    }
}

/// What a page asks, as its heading.
struct BookAsk: View {
    let question: String
    let palette: BookPalette
    @ScaledMetric(relativeTo: .title3) private var size: CGFloat = 19

    var body: some View {
        Text(question)
            .font(AppFont.display(points: size, weight: .bold))
            .foregroundStyle(palette.question.color())
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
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
