import SwiftUI

/// The page about the two of them, at the door: the server's question, and one line. Once he has written it, two
/// sets of footprints lie in the snow, or two pairs of shoes stand by the door.
///
/// These words are private. They go to their own card and nowhere else, so the page offers no chat, and dictation
/// is tidied on the phone: the Mac keeps a log of what it tidies.
struct BookUsPage: View {
    let model: BookModel
    let weather: BookWeatherModel
    let time: () -> Date
    let openMenu: () -> Void
    let turn: () -> Void

    var body: some View {
        let words = model.words(on: .us)
        BookNowPage(
            weather: weather, scene: .door, lanterns: model.lanterns, isTodayLit: model.isLit, hasTraces: !words.isBlank,
            showsTemperature: false, time: time, openMenu: openMenu
        ) { moment in
            let palette = moment.palette
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                if let draft = model.draft(on: .us) {
                    ask(draft, palette)
                } else {
                    BookKeptWords(
                        text: words, name: "answer", palette: palette, edit: { model.write(on: .us) },
                        delete: { Task { await model.takeBack(.us) } }, deleting: "It goes from your Mac too."
                    )
                    Text("You two, on the way home.")
                        .font(AppFont.display(style: .body, weight: .medium))
                        .foregroundStyle(palette.text.color())
                        .fixedSize(horizontal: false, vertical: true)
                    if model.couldNotKeep { BookCouldNotKeep(palette: palette) }
                    BookUnsentNote(saving: model.saving, palette: palette)
                    Button("Turn the page", action: turn)
                        .buttonStyle(.hxPrimary(.large))
                        .multilineTextAlignment(.center)
                        .padding(.top, HXSpace.sm)
                }
            }
        }
        .environment(\.dictationServer, nil)
    }

    private func ask(_ draft: BookModel.Draft, _ palette: BookPalette) -> some View {
        let isToday = draft.date == model.date, isNew = draft.original == ""
        return VStack(alignment: .leading, spacing: HXSpace.sm) {
            if isToday, let title = model.card(on: .us)?.title, !title.isBlank {
                Text(title)
                    .font(AppFont.display(style: .subheadline))
                    .foregroundStyle(palette.quiet.color())
            }
            BookAsk(question: draft.question ?? "", palette: palette)
            BookWriting(
                draft: draft, placeholder: "One line is plenty", palette: palette, from: draft.label(on: model.date),
                couldNotKeep: model.couldNotKeep, cancel: isToday && isNew ? nil : { model.stopWriting(on: .us) },
                done: { Task { await model.finish(draft) } }
            )
            .id(ObjectIdentifier(draft))
            if isToday, isNew {
                BookWhileEmpty(draft: draft) {
                    BookQuietRow { BookQuietButton(name: "Turn the page", palette: palette, action: turn) }
                }
            }
        }
    }
}
