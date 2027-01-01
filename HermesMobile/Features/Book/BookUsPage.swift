import SwiftUI

/// The page about the two of them, at the door: the server's question, and one line. Once he has written it, two
/// sets of footprints lie in the snow, or two pairs of shoes stand by the door.
///
/// These words are private (`BookPageKind.isPrivate`). They go to their own card and nowhere else, so the page offers
/// no chat.
struct BookUsPage: View {
    let model: BookModel
    let weather: BookWeatherModel
    let time: () -> Date
    let openMenu: () -> Void
    let turn: () -> Void
    @State private var pens = BookPens()

    var body: some View {
        let words = model.words(on: .us)
        BookNowPage(
            weather: weather, scene: .door, lanterns: model.lanternsHung, isTodayLit: model.hangsTodaysLantern, hasTraces: !words.isBlank,
            showsTemperature: false, least: BookFraming.doorRoom,
            microphone: { moment in model.draft(on: .us).map { BookMicrophone(pen: pens.pen(for: $0), palette: moment.palette) } }, time: time, openMenu: openMenu
        ) { moment in
            let palette = moment.palette
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                if let draft = model.draft(on: .us) {
                    ask(draft, palette)
                } else {
                    if !words.isBlank {
                        BookKeptWords(
                            text: words, name: "answer", isFirst: true, palette: palette, leftAsItIs: model.leftAsItIs("us"),
                            edit: { model.write(on: .us) },
                            delete: { Task { await model.takeBack(.us) } }, deleting: { "It goes from your Mac too, unless you changed it there." }
                        )
                    }
                    BookPlainLine(text: words.isBlank ? "That’s all on this page." : "You two, on the way home.", palette: palette)
                    if model.couldNotKeep { BookCouldNotKeep(palette: palette) }
                    BookUnsentNote(saving: model.saving, palette: palette)
                }
            }
            .bookCovered(on: .us)
        } main: { _ in
            if let draft = model.draft(on: .us) {
                BookWritingMain(pen: pens.pen(for: draft), turn: turn) { Task { await model.finish(draft) } }
            } else {
                Button("Turn the page", action: turn).buttonStyle(.hxPrimary(.large))
            }
        } choices: { moment in
            BookQuietRow {
                if let draft = model.draft(on: .us), draft.date != model.date || draft.original != "" {
                    BookCancel(pen: pens.pen(for: draft), palette: moment.palette) { model.stopWriting(on: .us) }
                }
            }
        }
    }

    private func ask(_ draft: BookModel.Draft, _ palette: BookPalette) -> some View {
        VStack(alignment: .leading, spacing: HXSpace.md) {
            VStack(alignment: .leading, spacing: HXSpace.xs) {
                if draft.date == model.date, let title = model.card(on: .us)?.title, !title.isBlank {
                    Text(title)
                        .font(AppFont.display(style: .subheadline))
                        .foregroundStyle(palette.quiet.color())
                }
                BookAsk(question: draft.question ?? "", palette: palette)
            }
            BookWriting(
                pen: pens.pen(for: draft), placeholder: "One line is plenty", palette: palette, from: draft.label(on: model.date),
                couldNotKeep: model.couldNotKeep
            )
            .id(ObjectIdentifier(draft))
        }
    }
}
