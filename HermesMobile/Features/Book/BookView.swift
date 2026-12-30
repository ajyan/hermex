import SwiftUI

/// The book: one page at a time, from `BookModel.pages`. It needs no server to open.
struct BookView: View {
    let model: BookModel
    let openMenu: () -> Void
    /// The Daily Brief, which "Open today" leads to on a server with no book.
    let openBrief: () -> Void
    /// Opens a new chat with his words as the draft. He sends it.
    let talk: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var weather: BookWeatherModel
    @State private var pager: BookPager
    @State private var touch = BookTouch()
    @State private var isOpen = false
    /// Whether the drag under way began on the sun, the hours or a field, which keep it.
    @State private var isDragTaken: Bool?

    init(
        server: URL, model: BookModel, openMenu: @escaping () -> Void, openBrief: @escaping () -> Void,
        talk: @escaping (String) -> Void
    ) {
        (self.model, self.openMenu, self.openBrief, self.talk) = (model, openMenu, openBrief, talk)
        #if DEBUG
        let weather = BookSample.launch?.weather ?? BookWeatherModel(server: server)
        #else
        let weather = BookWeatherModel(server: server)
        #endif
        _weather = State(initialValue: weather)
        _pager = State(initialValue: BookPager(on: model.startPage))
    }

    var body: some View {
        let kinds = model.pages
        BookPageTurn(
            pages: kinds.map { kind in BookPage(kind) { page(kind) } },
            current: pager.current, arriving: pager.arriving, isForward: pager.isForward, progress: pager.progress
        )
        .environment(\.bookTouch, touch)
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .onChanged { _ in
                    if isDragTaken == nil { isDragTaken = touch.isTaken || touch.isWriting }
                }
                .onEnded { drag in
                    defer { isDragTaken = nil }
                    guard isDragTaken != true, let step = BookPager.step(from: drag.startLocation, moved: drag.translation)
                    else { return }
                    turn(step)
                }
        )
        .accessibilityScrollAction { edge in
            switch edge {
            case .trailing: turn(1)
            case .leading: turn(-1)
            default: break
            }
        }
        .hxSensoryFeedback(.success, trigger: model.savedCount)
        .onAppear {
            // Coming back from a screen over the book is not opening it.
            guard !isOpen else { return }
            isOpen = true
            model.open()
            pager.show(model.startPage)
            #if DEBUG
            if let page = BookSample.launch?.page, model.pages.contains(page) { pager.show(page) }
            #endif
        }
        .task(id: model.date) { await model.sync() }
        .onChange(of: pager.current) { page, _ in model.turned(from: page) }
        .onChange(of: kinds) { _, kinds in
            // Half-said words go with him from the one-line page.
            if pager.current == .oneLine, !kinds.contains(.oneLine), model.closeDraft != nil, kinds.contains(.close) {
                pager.show(.close)
            } else if pager.current == .letter, !kinds.contains(.letter), kinds.contains(.close) {
                // Paused from its own menu: the morning goes on from there.
                pager.show(.close)
            } else {
                pager.settle(in: kinds)
            }
        }
        #if DEBUG
        .task {
            await BookSample.speak(into: model)
            for _ in 0..<(BookSample.launch?.turns ?? 0) {
                try? await Task.sleep(for: .seconds(1))
                turn(1)
            }
        }
        #endif
    }

    private func turn(_ step: Int) {
        guard pager.turn(by: step, in: model.pages, reduceMotion: reduceMotion) else { return }
        // At once, so that no question arrives on a page that is on its way out.
        model.leaveQuestion()
        guard step > 0 else { return }
        Task { await model.usedPages() }
    }

    private var time: () -> Date {
        #if DEBUG
        if let sample = BookSample.launch { return sample.time }
        #endif
        return { Date() }
    }

    /// To add a page, add its view here and its place in `BookModel.pages`.
    @ViewBuilder
    private func page(_ kind: BookPageKind) -> some View {
        switch kind {
        case .oneLine:
            BookOneLinePage(
                model: model, weather: weather, time: time, openMenu: openMenu, turn: { turn(1) }, talk: talk
            )
        case .close:
            BookClosePage(
                model: model, weather: weather, time: time, openMenu: openMenu, turnBack: { turn(-1) }, talk: talk
            )
        case .question:
            BookQuestionPage(model: model, weather: weather, time: time, openMenu: openMenu, turn: { turn(1) }, talk: talk)
        case .us:
            BookUsPage(model: model, weather: weather, time: time, openMenu: openMenu, turn: { turn(1) })
        case .letter:
            BookLetterPage(model: model, weather: weather, time: time, openMenu: openMenu, turn: { turn(1) })
        case .opening, .followUp:
            opening
        }
    }

    private var opening: BookOpeningPage {
        var startingHour: Double?
        #if DEBUG
        startingHour = BookSample.launch?.startingHour
        #endif
        return BookOpeningPage(
            weather: weather, lanterns: model.lanterns, isTodayLit: model.isLit, time: time, startingHour: startingHour,
            openMenu: openMenu, openToday: { model.hasPages ? turn(1) : openBrief() },
            oneLine: model.hasPages ? { model.oneLineMode = true } : nil
        )
    }
}
