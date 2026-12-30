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
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var weather: BookWeatherModel
    @State private var turner: BookTurner
    @State private var capture = BookPageCapture()
    @State private var isOpen = false
    /// No other screen lies over the book.
    @State private var isShowing = false
    /// The pictures of this page and the ones beside it, so that a page is whole from the first moment of its turn.
    @State private var pictures: [BookPictures] = []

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
        _turner = State(initialValue: BookTurner(on: model.startPage))
    }

    var body: some View {
        let kinds = model.pages, pager = turner.pager
        let _ = prepare(kinds)
        ZStack {
            ForEach(shown(kinds), id: \.self) { kind in
                let isOver = pager.turn.map { $0.leaf == nil ? kind == $0.to : kind == $0.under } ?? true
                page(kind)
                    .environment(\.bookArrival, arrival(on: kind, isUp: pager.turn == nil))
                    .modifier(BookCrossfade(pager: pager, isArriving: pager.turn?.leaf == nil && pager.turn?.to == kind))
                    .zIndex(isOver ? 1 : 0)
                    .accessibilityHidden(pager.turn != nil && pager.turn?.to != kind)
            }
            .modifier(BookGive(pager: pager))
            .allowsHitTesting(pager.turn == nil)
            BookTurnLayer(pager: pager)
                .ignoresSafeArea()
                .zIndex(2)
        }
        .background { BookPageAnchor(capture: capture).ignoresSafeArea() }
        .background { arrowKeys }
        .environment(\.bookTouch, turner.touch)
        .contentShape(Rectangle())
        .gesture(BookTurnGesture(turner: turner))
        .accessibilityScrollAction { edge in
            switch edge {
            case .trailing: turn(1)
            case .leading: turn(-1)
            default: break
            }
        }
        .hxSensoryFeedback(.success, trigger: model.savedCount)
        .onGeometryChange(for: Room.self) { Room(size: $0.size, safeArea: $0.safeAreaInsets) } action: { room in
            // The keyboard's share of the page is not the page's.
            capture.safeArea = room.safeArea
            guard turner.width != room.size.width else { return }
            turner.finishNow()
            turner.width = room.size.width
        }
        .onChange(of: typeSize) { turner.finishNow() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in turner.finishNow() }
        .onAppear {
            isShowing = true
            // Coming back from a screen over the book is not opening it.
            guard !isOpen else { return }
            isOpen = true
            model.open()
            turner.show(model.startPage)
            #if DEBUG
            if let page = BookSample.launch?.page, model.pages.contains(page) { turner.show(page) }
            #endif
        }
        .onDisappear {
            isShowing = false
            turner.finishNow()
        }
        .task(id: model.date) { await model.sync() }
        .task(id: PicturesNeeded(pages: beside(kinds), land: land, isUp: pager.turn == nil)) { await holdPictures(beside(kinds)) }
        .task(id: cue) { await arrive(cue) }
        .onChange(of: model.isHardDay) {
            // The page he is on is not darkened to come up again.
            if model.isHardDay { model.entered(pager.current) }
        }
        .onChange(of: pager.current) { page, _ in turned(from: page) }
        .onChange(of: kinds) { _, kinds in
            // Half-said words go with him from the one-line page.
            if pager.current == .oneLine, !kinds.contains(.oneLine), model.closeDraft != nil, kinds.contains(.close) {
                turner.show(.close)
            } else if pager.turn == nil, pager.current == .letter, !kinds.contains(.letter), kinds.contains(.close) {
                // Paused from its own menu: the morning goes on from there.
                turner.show(.close)
            } else {
                turner.pagesChanged(to: kinds)
            }
        }
        #if DEBUG
        .task { await BookSample.play(model: model, turner: turner) }
        #endif
    }

    private struct Room: Equatable {
        let size: CGSize
        let safeArea: EdgeInsets
    }

    /// The page that is up, and the one it is turning to.
    private func shown(_ kinds: [BookPageKind]) -> [BookPageKind] {
        let pager = turner.pager
        let shown = kinds.filter { $0 == pager.current || $0 == pager.turn?.to }
        // A page that has just left the book still leaves one to show.
        return shown.isEmpty ? Array(kinds.prefix(1)) : shown
    }

    // MARK: Turning

    /// Tells the turner what it needs of this view. None of it is watched.
    private func prepare(_ kinds: [BookPageKind]) {
        // Changed pages reach a turn under way through `pagesChanged`.
        if turner.pager.turn == nil { turner.pages = kinds }
        turner.reduceMotion = reduceMotion
        turner.leaf = { [turner, capture] kind in
            let picture = kind == turner.pager.current ? capture.pageOnScreen()
                : capture.picture(of: page(kind).environment(\.bookArrival, arrival(on: kind, isUp: false)))
            return picture.map { BookLeaf(picture: $0, back: (turner.touch.palettes[kind] ?? .night).leaf) }
        }
    }

    private func turn(_ step: Int) {
        // At once, so that no question arrives on a page that is on its way out.
        if turner.turn(step) { model.leaveQuestion() }
    }

    private func turned(from page: BookPageKind) {
        let kinds = model.pages, current = turner.pager.current
        model.turned(from: page)
        model.leaveQuestion()
        guard let before = kinds.firstIndex(of: page), let now = kinds.firstIndex(of: current), now > before else { return }
        Task { await model.usedPages() }
    }

    /// The arrows turn the page while no field has them.
    private var arrowKeys: some View {
        Group {
            Button("Next page") { if !turner.touch.isTyping { turn(1) } }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Page before") { if !turner.touch.isTyping { turn(-1) } }.keyboardShortcut(.leftArrow, modifiers: [])
        }
        .disabled(!isShowing)
        .hidden()
        .accessibilityHidden(true)
    }

    // MARK: Arriving

    private func arrival(on kind: BookPageKind, isUp: Bool) -> BookArrival {
        var held: Double?
        #if DEBUG
        held = BookSample.launch?.entrance
        #endif
        return BookArrival(
            page: kind, isUp: isUp, hasPlayed: model.hasEntered(kind), isQuiet: model.isHardDay, reduceMotion: reduceMotion, held: held
        )
    }

    /// The page whose entrance is due now, nil when none is.
    private var cue: BookPageKind? {
        let pager = turner.pager, page = pager.current
        let isUp = pager.turn == nil && isShowing && scenePhase == .active && !AppLock.shared.showsLockWindow
        let subject = BookEntrance.Subject(
            hasTraces: !model.words(on: .us).isBlank, isTodayLit: model.isLit, hasArrivingLetter: model.arrivingLetter != nil
        )
        return BookEntrance.plays(on: page, isUp: isUp, hasPlayed: model.hasEntered(page), isQuiet: model.isHardDay, subject) ? page : nil
    }

    private func arrive(_ page: BookPageKind?) async {
        guard let page else { return }
        await holdPictures([page])
        guard (try? await Task.sleep(for: .seconds(HXMotion.settle))) != nil else { return }
        model.entered(page)
    }

    // MARK: Pictures

    private struct PicturesNeeded: Equatable {
        let pages: [BookPageKind]
        let land: BookLand
        let isUp: Bool
    }

    private var land: BookLand {
        let forecast: BookForecast? = switch weather.state {
        case .none: nil
        case .live(let forecast), .old(let forecast): forecast
        }
        return BookDayWords(BookDay(now: time(), forecast: forecast, hemisphere: weather.hemisphere)).land
    }

    private func beside(_ kinds: [BookPageKind]) -> [BookPageKind] {
        guard let index = kinds.firstIndex(of: turner.pager.current) else { return [] }
        return Array(kinds[max(0, index - 1)...min(kinds.count - 1, index + 1)])
    }

    private func holdPictures(_ pages: [BookPageKind]) async {
        guard turner.pager.turn == nil else { return }
        let land = land
        var held: [BookPictures?] = []
        for scene in Set(pages.flatMap(\.scenes)) { held.append(await BookArt.pictures(scene, land)) }
        if pages.contains(.letter) {
            held.append(await BookRoomLook.current.pictures())
            for keepsake in Set(model.room.placed.map { BookKeepsake(of: $0.letter) }) { held.append(await BookArt.pictures(of: keepsake)) }
        }
        if !Task.isCancelled, pages.count > 1 { pictures = held.compactMap { $0 } }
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

private extension BookPageKind {
    /// The scenes a page shows of the world outside. Her room's window looks out on the yard.
    var scenes: [BookScene] {
        switch self {
        case .opening, .oneLine, .close: [.wide]
        case .question, .followUp: [.tree]
        case .us: [.door]
        case .letter: [.yard]
        }
    }
}

/// Under Reduce Motion the next page fades in over the last. Only this follows the fade.
private struct BookCrossfade: ViewModifier {
    let pager: BookPager
    let isArriving: Bool

    func body(content: Content) -> some View {
        content.compositingGroup().opacity(isArriving ? pager.progress : 1)
    }
}

/// The first and the last page stretch a little under a finger that asks for more. Only this follows it.
private struct BookGive: ViewModifier {
    let pager: BookPager

    func body(content: Content) -> some View { content.modifier(Stretch(share: pager.stretch)) }

    /// Wider by a share of itself, held at the far edge from the finger's way, so no gap opens beside it.
    private struct Stretch: GeometryEffect {
        var share: Double

        var animatableData: Double {
            get { share }
            set { share = newValue }
        }

        func effectValue(size: CGSize) -> ProjectionTransform {
            ProjectionTransform(CGAffineTransform(a: 1 + abs(share), b: 0, c: 0, d: 1, tx: min(0, share) * size.width, ty: 0))
        }
    }
}
