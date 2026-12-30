import SwiftUI

/// The book: its pages in order, one at a time, starting from the first. It needs no server to open.
struct BookView: View {
    let openMenu: () -> Void
    /// The Daily Brief, which "Open today" leads to until the next page exists.
    let openBrief: () -> Void

    @State private var weather: BookWeatherModel
    @State private var index = 0

    init(server: URL, openMenu: @escaping () -> Void, openBrief: @escaping () -> Void) {
        self.openMenu = openMenu
        self.openBrief = openBrief
        #if DEBUG
        let weather = BookSample.launch?.weather ?? BookWeatherModel(server: server)
        #else
        let weather = BookWeatherModel(server: server)
        #endif
        _weather = State(initialValue: weather)
    }

    /// Every page there is, in order. To add one, add its line here.
    private var pages: [BookPage] {
        [
            BookPage(.opening) { opening },
        ]
    }

    var body: some View {
        let page = pages[index]
        page.content.id(page.kind)
    }

    private func turn() {
        if index + 1 < pages.count { index += 1 } else { openBrief() }
    }

    private var opening: BookOpeningPage {
        #if DEBUG
        if let sample = BookSample.launch {
            return BookOpeningPage(
                weather: weather, lanterns: 29, time: sample.time, startingHour: sample.startingHour,
                openMenu: openMenu, openToday: turn
            )
        }
        #endif
        return BookOpeningPage(weather: weather, openMenu: openMenu, openToday: turn)
    }
}
