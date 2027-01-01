import SwiftUI

/// The first page of a morning that is one line: the weather and one large microphone. Once he has said something
/// it holds his words, and today's lantern when the server has them.
struct BookOneLinePage: View {
    let model: BookModel
    let weather: BookWeatherModel
    let time: () -> Date
    let openMenu: () -> Void
    let turn: () -> Void
    let talk: (String) -> Void

    var body: some View {
        BookNowPage(
            weather: weather, lanterns: model.lanternsHung, isTodayLit: model.hangsTodaysLantern, showsTemperature: true, time: time,
            openMenu: openMenu
        ) { moment in
            VStack(spacing: HXSpace.sm) {
                if let draft = model.draft(on: .oneLine) {
                    Text(moment.words.advice)
                        .font(AppFont.display(style: .body, weight: .medium))
                        .foregroundStyle(moment.palette.text.color())
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .bookFirst()
                    BookWriting(
                        draft: draft, placeholder: "One line is plenty", palette: moment.palette, startsAsMicrophone: true,
                        from: draft.label(on: model.date), couldNotKeep: model.couldNotKeep, turnOn: turn,
                        cancel: model.line.isBlank && draft.label(on: model.date) == nil ? nil : { model.stopWriting(on: .oneLine) },
                        done: { Task { await model.finish(draft) } }
                    )
                    .id(ObjectIdentifier(draft))
                } else {
                    kept(moment)
                }
                BookPageFoot(
                    weather: weather, now: moment.day.now, palette: moment.palette, isDay: moment.isDay,
                    choice: BookPageFoot.Choice(name: "The whole book") { model.oneLineMode = false }
                )
            }
        }
    }

    private func kept(_ moment: BookMoment) -> some View {
        VStack(alignment: .leading, spacing: HXSpace.sm) {
            BookKeptWords(
                text: model.line, isFirst: true, palette: moment.palette, leftAsItIs: model.leftAsItIs("line"),
                talk: { talk(model.line) },
                edit: { model.write(on: .oneLine) }, delete: { Task { await model.finish(.oneLine, text: "") } }
            )
            if model.couldNotKeep { BookCouldNotKeep(palette: moment.palette) }
            if let line = BookSavingWords.line(model.saving) {
                Text(line)
                    .font(AppFont.display(style: .subheadline))
                    .foregroundStyle(moment.palette.quiet.color())
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Turn the page", action: turn)
                .buttonStyle(.hxPrimary(.large))
                .padding(.top, HXSpace.sm)
        }
    }
}
