import SwiftUI

/// The first page of a morning that is one line: the weather and one large microphone. Once he has said something
/// it holds his words. Today's lantern is lit on the last page and hangs here after that.
struct BookOneLinePage: View {
    let model: BookModel
    let weather: BookWeatherModel
    let time: () -> Date
    let openMenu: () -> Void
    let turn: () -> Void
    let talk: (String) -> Void

    @State private var pens = BookPens()

    var body: some View {
        BookNowPage(
            weather: weather, showsTemperature: true, least: BookFraming.farRoom,
            microphone: { moment in
                model.draft(on: .oneLine).map { BookMicrophone(pen: pens.pen(for: $0), palette: moment.palette, startsAsMicrophone: true) }
            },
            time: time, openMenu: openMenu
        ) { moment, isStirring in
            BookHousePicture(moment: moment, lanterns: model.lanternsHung, isTodayLit: model.hangsTodaysLantern, isStirring: isStirring) {
                if model.draft(on: .oneLine) == nil { BookKeptShape(text: model.line) }
            }
        } words: { moment in
            VStack(alignment: .leading, spacing: HXSpace.md) {
                if let draft = model.draft(on: .oneLine) {
                    BookWeatherLine(text: moment.words.advice, weather: weather, now: moment.day.now, palette: moment.palette)
                        .accessibilityElement(children: .combine)
                        .bookFirst()
                    BookWriting(
                        pen: pens.pen(for: draft), placeholder: "One line is plenty", palette: moment.palette, startsAsMicrophone: true,
                        from: draft.label(on: model.date), couldNotKeep: model.couldNotKeep
                    )
                    .id(ObjectIdentifier(draft))
                } else {
                    kept(moment)
                }
            }
        } main: { _ in
            if let draft = model.draft(on: .oneLine) {
                BookWritingMain(pen: pens.pen(for: draft), turn: turn) { Task { await model.finish(draft) } }
            } else {
                Button("Turn the page", action: turn).buttonStyle(.hxPrimary(.large))
            }
        } choices: { moment in
            // The page shows the temperature, so it always credits Apple too.
            if let draft = model.draft(on: .oneLine), !model.line.isBlank || draft.label(on: model.date) != nil {
                BookWeatherRow(weather: weather, palette: moment.palette) {
                    BookCancel(pen: pens.pen(for: draft), palette: moment.palette) { model.stopWriting(on: .oneLine) }
                }
            } else {
                BookWeatherRow(weather: weather, palette: moment.palette) {
                    BookQuietButton(name: "The whole book", palette: moment.palette) { model.oneLineMode = false }
                }
            }
        }
    }

    @ViewBuilder
    private func kept(_ moment: BookMoment) -> some View {
        BookKeptWords(
            text: model.line, isFirst: true, palette: moment.palette, leftAsItIs: model.leftAsItIs("line"),
            talk: { talk(model.line) },
            edit: { model.write(on: .oneLine) }, delete: { Task { await model.finish(.oneLine, text: "") } }
        )
        if model.couldNotKeep { BookCouldNotKeep(palette: moment.palette) }
        if let line = BookSavingWords.line(model.saving, showsLantern: model.hangsTodaysLantern) {
            Text(line)
                .font(AppFont.display(style: .subheadline))
                .foregroundStyle(moment.palette.quiet.color())
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
