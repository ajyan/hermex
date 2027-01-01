import SwiftUI

/// Makes the book's pages, for the screen and for the picture a page bends with. It holds nothing that turns them, so
/// that a turner can keep it (`BookTurner.leaf`).
/// To add a page, add its view here and its place in `BookModel.pages`.
struct BookPages {
    let model: BookModel
    let weather: BookWeatherModel
    let openMenu: () -> Void
    let openBrief: () -> Void
    let talk: (String) -> Void
    /// Turns this many pages, back when below zero.
    let turn: (Int) -> Void

    @MainActor @ViewBuilder
    func page(_ kind: BookPageKind) -> some View {
        switch kind {
        case .oneLine:
            BookOneLinePage(model: model, weather: weather, time: Self.time, openMenu: openMenu, turn: { turn(1) }, talk: talk)
        case .close:
            BookClosePage(model: model, weather: weather, time: Self.time, openMenu: openMenu, turnBack: { turn(-1) }, talk: talk)
        case .question:
            BookQuestionPage(model: model, weather: weather, time: Self.time, openMenu: openMenu, turn: { turn(1) }, talk: talk)
        case .us:
            BookUsPage(model: model, weather: weather, time: Self.time, openMenu: openMenu, turn: { turn(1) })
        case .letter:
            BookLetterPage(model: model, weather: weather, time: Self.time, openMenu: openMenu, turn: { turn(1) })
        case .opening, .followUp:
            opening
        }
    }

    @MainActor private var opening: BookOpeningPage {
        var startingHour: Double?
        #if DEBUG
        startingHour = BookSample.launch?.startingHour
        #endif
        return BookOpeningPage(
            weather: weather, lanterns: model.lanternsHung, isTodayLit: model.hangsTodaysLantern, time: Self.time, startingHour: startingHour,
            openMenu: openMenu, openToday: { model.hasPages ? turn(1) : openBrief() },
            oneLine: model.hasPages ? { model.oneLineMode = true } : nil
        )
    }

    @MainActor static var time: () -> Date {
        #if DEBUG
        if let sample = BookSample.launch { return sample.time }
        #endif
        return { Date() }
    }
}

extension BookPageKind {
    /// The scenes a page shows of the world outside. Her room's window looks out on the yard.
    var scenes: [BookScene] {
        switch self {
        case .opening: [.wide]
        case .oneLine, .close: [.wide, .far]
        case .question, .followUp: [.tree, .far]
        case .us: [.door]
        case .letter: [.yard]
        }
    }
}

extension View {
    /// What VoiceOver reads first once the page has turned: its title or its question, or his words where they stand.
    func bookFirst(_ isFirst: Bool = true) -> some View { modifier(BookFirst(isFirst: isFirst)) }
}

private struct BookFirst: ViewModifier {
    let isFirst: Bool
    @Environment(\.bookArrival) private var arrival
    @AccessibilityFocusState private var isRead: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityFocused($isRead)
            .task(id: arrival.isUp) {
                // `BookView` has said that the screen changed. The focus moves once that has been heard.
                guard isFirst, arrival.hasTurned, arrival.isUp, UIAccessibility.isVoiceOverRunning,
                      (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
                isRead = true
            }
    }
}
