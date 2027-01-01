import SwiftUI

/// The last page, where the book opens for the rest of the day once the morning is done: today's lantern on the
/// tree, what he said today, and a place for a quick line.
struct BookClosePage: View {
    let model: BookModel
    let weather: BookWeatherModel
    let time: () -> Date
    let openMenu: () -> Void
    let turnBack: () -> Void
    let talk: (String) -> Void

    @Environment(\.bookArrival) private var arrival
    @State private var pens = BookPens()

    var body: some View {
        BookNowPage(
            weather: weather, showsTemperature: false, least: BookFraming.farRoom,
            microphone: { moment in model.closeDraft.map { BookMicrophone(pen: pens.pen(for: $0), palette: moment.palette) } }, time: time, openMenu: openMenu
        ) { moment, isStirring in
            BookHousePicture(moment: moment, lanterns: model.lanterns, isTodayLit: model.isLit, isStirring: isStirring) {
                // Also while he writes, when they step aside: the picture stays as it was.
                heading(moment.palette)
                if !model.line.isBlank { BookKeptShape(text: model.line) }
                ForEach(model.quickLines) { BookKeptShape(text: $0.text, time: $0.time()) }
            }
        } words: { moment in
            let palette = moment.palette, draft = model.closeDraft
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                heading(palette)
                .accessibilityElement(children: .combine)
                .bookFirst()

                if let draft {
                    BookWriting(
                        pen: pens.pen(for: draft), placeholder: "A quick line", palette: palette,
                        from: draft.label(on: model.date), couldNotKeep: model.couldNotKeep
                    )
                    .id(ObjectIdentifier(draft))
                    .padding(.top, HXSpace.xs)
                } else {
                    kept(palette)
                    if model.couldNotKeep { BookCouldNotKeep(palette: palette) }
                }
            }
        } main: { _ in
            if let draft = model.closeDraft {
                BookWritingMain(pen: pens.pen(for: draft), turn: nil) { Task { await model.finish(draft) } }
            } else {
                Button("Add a line") { model.write(on: .close) }.buttonStyle(.hxPrimary(.large))
            }
        } choices: { moment in
            BookQuietRow {
                if let draft = model.closeDraft {
                    BookCancel(pen: pens.pen(for: draft), palette: moment.palette) { model.stopWriting(on: draft.page) }
                } else {
                    BookQuietButton(name: "Turn back", palette: moment.palette, action: turnBack)
                }
            }
        }
        // Not while it only shows under a page that may fall back.
        .onChange(of: arrival.isUp, initial: true) { if arrival.isUp { model.reachedClose() } }
    }

    private func heading(_ palette: BookPalette) -> some View {
        VStack(alignment: .leading, spacing: HXSpace.xs) {
            Text("That’s today")
                .font(AppFont.display(style: .largeTitle, weight: .bold))
                .foregroundStyle(palette.text.color())
            Text(note)
                .font(AppFont.display(style: .subheadline))
                .foregroundStyle(palette.quiet.color())
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var note: String {
        let invitation = "Add a line whenever you like."
        return switch model.saving {
        case .nothing: model.isLit ? "Your lantern is lit. \(invitation)" : invitation
        case .saved: "Your lantern is lit. \(invitation)"
        case .sending, .waiting, .refused: BookSavingWords.line(model.saving) ?? invitation
        }
    }

    /// His one line, then the quick lines. They step aside while he writes.
    @ViewBuilder
    private func kept(_ palette: BookPalette) -> some View {
        if !model.line.isBlank {
            BookKeptWords(
                text: model.line, palette: palette, leftAsItIs: model.leftAsItIs("line"), talk: { talk(model.line) },
                edit: { model.write(on: .oneLine) }, delete: { Task { await model.finish(.oneLine, text: "") } }
            )
        }
        ForEach(model.quickLines) { line in
            BookKeptWords(
                text: line.text, time: line.time(), palette: palette, leftAsItIs: model.leftAsItIs(line.id),
                talk: { talk(line.text) },
                edit: { model.write(on: .close, replacing: line) }, delete: { Task { await model.change(line, to: "") } }
            )
        }
    }
}
