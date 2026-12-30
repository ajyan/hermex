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

    var body: some View {
        BookNowPage(
            weather: weather, lanterns: model.lanterns, isTodayLit: model.isLit, showsTemperature: false, time: time,
            openMenu: openMenu
        ) { moment in
            let palette = moment.palette, draft = model.closeDraft
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                VStack(alignment: .leading, spacing: HXSpace.xs) {
                    Text("That's today")
                        .font(AppFont.display(style: .largeTitle, weight: .bold))
                        .foregroundStyle(palette.text.color())
                    Text(note)
                        .font(AppFont.display(style: .subheadline))
                        .foregroundStyle(palette.quiet.color())
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .bookFirst()

                if let draft {
                    BookWriting(
                        draft: draft, placeholder: "A quick line", palette: palette,
                        from: draft.label(on: model.date), couldNotKeep: model.couldNotKeep,
                        cancel: { model.stopWriting(on: draft.page) }, done: { Task { await model.finish(draft) } }
                    )
                    .id(ObjectIdentifier(draft))
                    .padding(.bottom, HXSpace.md)
                } else {
                    kept(palette)
                    if model.couldNotKeep { BookCouldNotKeep(palette: palette) }
                    Button("Add a line") { model.write(on: .close) }
                        .buttonStyle(.hxPrimary(.large))
                        .padding(.top, HXSpace.sm)
                    BookQuietButton(name: "Turn back", palette: palette, action: turnBack)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        // Not while it only shows under a page that may fall back.
        .onChange(of: arrival.isUp, initial: true) { if arrival.isUp { model.reachedClose() } }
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
                text: model.line, palette: palette, wasLeftAsItIs: model.wasLeftAsItIs("line"), talk: { talk(model.line) },
                edit: { model.write(on: .oneLine) }, delete: { Task { await model.finish(.oneLine, text: "") } }
            )
        }
        ForEach(model.quickLines) { line in
            BookKeptWords(
                text: line.text, time: line.time(), palette: palette, wasLeftAsItIs: model.wasLeftAsItIs(line.id),
                talk: { talk(line.text) },
                edit: { model.write(on: .close, replacing: line) }, delete: { Task { await model.change(line, to: "") } }
            )
        }
    }
}
