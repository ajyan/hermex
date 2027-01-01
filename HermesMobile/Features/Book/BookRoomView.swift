import SwiftUI

/// Her room, to look round in. Each object opens its letter, and the box the older ones. It opens from the letter's
/// page and from Brain › Letters.
struct BookRoomView: View {
    let model: BookModel
    let weather: BookWeatherModel
    var time: () -> Date = { Date() }

    @Environment(\.dismiss) private var dismiss
    /// The letter's page, when it is opened from there.
    @Environment(\.bookArrival) private var arrival
    @State private var shown: Shown?

    enum Shown: Identifiable, Hashable {
        case letter(String), box

        var id: Self { self }
    }

    var body: some View {
        let room = model.room
        BookNowPage(
            weather: weather, showsTemperature: false,
            top: .init(isIndoors: true, title: "Her room", closes: true), pictureFade: 64, wordsFillPage: true, time: time, openMenu: { dismiss() }
        ) { moment, isStirring in
            BookRoomPicture(
                room: room, moment: moment, lanterns: model.lanternsHung, isTodayLit: model.hangsTodaysLantern, isStirring: isStirring,
                open: { letter in shown = letter.date.map { .letter($0) } }, openBox: { shown = .box }
            )
            .accessibilityElement(children: .contain)
        } words: { moment in
            VStack(alignment: .leading, spacing: HXSpace.sm) {
                BookPlainLine(
                    text: room.placed.isEmpty ? "Each letter leaves something here." : "Tap something to read its letter.",
                    palette: moment.palette
                )
                // The letters whose things stand in the room. The box has its own list.
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(room.placed) { placed in
                        Button { shown = .letter(placed.id) } label: {
                            BookLetterRow(letter: placed.letter, palette: moment.palette, isSecond: room.isSecond(placed.letter))
                        }
                            .buttonStyle(.hxPress(.row))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .sheet(item: $shown) { shown in
                switch shown {
                case .letter(let date): BookLetterSheet(model: model, date: date, palette: moment.palette)
                case .box: BookBoxSheet(model: model, palette: moment.palette)
                }
            }
        } main: { _ in
        } choices: { _ in
        }
        .bookClock(of: arrival.page)
        .task { await model.syncIfOff() }
        // Paused, here or on the Mac.
        .onChange(of: model.isHerPaused) { _, isPaused in if isPaused { dismiss() } }
        #if DEBUG
        .task { if let sample = BookSample.launch?.shown(in: room) { shown = sample } }
        #endif
    }
}

/// The way into her room from a screen outside the book. Nothing while pages about her are paused, or where the server
/// has no room.
struct BookRoomLink: View {
    private let server: URL
    /// Made as he opens the room.
    @State private var weather: BookWeatherModel?
    @Environment(BookModel.self) private var book: BookModel?
    @State private var isOpen = false

    init(server: URL) { self.server = server }

    var body: some View {
        if let book, book.hasRoom {
            Button {
                weather = weather ?? BookWeatherModel(server: server)
                isOpen = true
            } label: {
                Label { Text(verbatim: "Her room") } icon: { Image(systemName: "door.left.hand.open") }
            }
            .buttonStyle(.hxSecondary)
            .fullScreenCover(isPresented: $isOpen) { if let weather { BookRoomView(model: book, weather: weather) } }
        }
    }
}
