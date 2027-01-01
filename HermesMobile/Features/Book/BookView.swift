import SwiftUI

/// The book: one page at a time, from `BookModel.pages`. It needs no server to open.
struct BookView: View {
    let model: BookModel
    /// The menu lies over the book, with the clock on it.
    var isUnderMenu = false
    let openMenu: () -> Void
    /// The Daily Brief, which "Open today" leads to on a server with no book.
    let openBrief: () -> Void
    /// Opens a new chat with his words as the draft. He sends it.
    let talk: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    /// Made once, however often SwiftUI makes this view, as the turner is.
    @StateObject private var start: BookStart
    @StateObject private var turner: BookTurner
    @State private var capture = BookPageCapture()
    @State private var isOpen = false
    /// No other screen lies over the book.
    @State private var isShowing = false
    /// The pictures of this page and the ones beside it, so that a page is whole from the first moment of its turn.
    @State private var pictures: [AnyObject] = []

    init(
        server: URL, model: BookModel, isUnderMenu: Bool = false, openMenu: @escaping () -> Void, openBrief: @escaping () -> Void,
        talk: @escaping (String) -> Void, turner: @escaping @MainActor (BookPageKind) -> BookTurner = { BookTurner(on: $0) }
    ) {
        (self.model, self.openMenu, self.openBrief, self.talk) = (model, openMenu, openBrief, talk)
        self.isUnderMenu = isUnderMenu
        _start = StateObject(wrappedValue: BookStart.take(for: server))
        _turner = StateObject(wrappedValue: turner(model.startPage))
    }

    private var weather: BookWeatherModel { start.weather }

    var body: some View {
        let kinds = model.pages, pager = turner.pager
        let _ = prepare(kinds)
        ZStack {
            ForEach(shown(kinds), id: \.self) { kind in
                let isOver = pager.turn.map { $0.leaf == nil ? kind == $0.to : kind == $0.under } ?? true
                pages.page(kind)
                    .environment(\.bookArrival, arrival(on: kind))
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
        // The page he leaves keeps its clock until the turn has landed.
        .bookClock(of: pager.current, isOff: isUnderMenu)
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
            model.isUp = true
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
            model.isUp = false
            turner.finishNow()
            model.leftBook()
        }
        .task(id: model.date) { await model.sync() }
        .task(id: PicturesNeeded(pages: beside(kinds), look: look, isUp: pager.turn == nil)) { await holdPictures(beside(kinds)) }
        .task(id: cue) { await arrive(cue) }
        .onChange(of: [model.isHardDay, isOpen]) { before, now in
            // It turned hard under his hands: the page he is on is not darkened to come up again.
            if now == [true, true], before == [false, true] { model.entered(pager.current) }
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
        // Not this view: it holds the turner.
        turner.leaf = { [weak turner, weak capture, pages, model, reduceMotion] kind in
            guard let turner, let capture else { return nil }
            let coming = Self.arrival(on: kind, model, turner.touch, isUp: false, reduceMotion: reduceMotion)
            let picture = kind == turner.pager.current ? capture.pageOnScreen()
                : capture.picture(of: pages.page(kind).environment(\.bookArrival, coming))
            return picture.map { BookLeaf(picture: $0, back: (turner.touch.palettes[kind] ?? .night).leaf) }
        }
    }

    private var pages: BookPages {
        BookPages(
            model: model, weather: weather, openMenu: openMenu, openBrief: openBrief, talk: talk,
            turn: { [weak turner, model] step in
                // At once, so that no question arrives on a page that is on its way out.
                if turner?.turn(step) == true { model.leaveQuestion() }
            }
        )
    }

    private func turn(_ step: Int) { pages.turn(step) }

    private func turned(from page: BookPageKind) {
        model.turned(from: page)
        model.leaveQuestion()
        // An entrance it cut short is not taken up again.
        turner.touch.shares[page] = nil
        if isOpen { AccessibilityNotification.ScreenChanged().post() }
    }

    /// The arrows turn the page while no field has them and nothing lies over it.
    private var arrowKeys: some View {
        Group {
            Button("Next page") { arrow(1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Page before") { arrow(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
        }
        .disabled(!isShowing)
        .hidden()
        .accessibilityHidden(true)
    }

    private func arrow(_ step: Int) {
        if !turner.touch.isTyping, !capture.isCovered { turn(step) }
    }

    // MARK: Arriving

    private func arrival(on kind: BookPageKind) -> BookArrival {
        var arrival = Self.arrival(on: kind, model, turner.touch, isUp: turner.pager.turn == nil, reduceMotion: reduceMotion)
        (arrival.isShown, arrival.hasTurned) = (isShown, turner.hasTurned)
        return arrival
    }

    static func arrival(
        on kind: BookPageKind, _ model: BookModel, _ touch: BookTouch, isUp: Bool, reduceMotion: Bool
    ) -> BookArrival {
        let hasPlayed = model.hasEntered(kind)
        // A turn holds an entrance where it is, as the leaf does. If the page falls back, it goes on from there.
        var held = hasPlayed && !isUp ? touch.shares[kind].flatMap { $0 < 1 ? $0 : nil } : nil
        #if DEBUG
        held = BookSample.launch?.entrance ?? held
        #endif
        var arrival = BookArrival(
            page: kind, isUp: isUp, hasPlayed: hasPlayed, isQuiet: model.isHardDay, reduceMotion: reduceMotion, held: held
        )
        arrival.hasNewObject = model.hasNewObject
        return arrival
    }

    /// Nothing lies over the book, and he is here.
    private var isShown: Bool { isShowing && scenePhase == .active && !AppLock.shared.showsLockWindow }

    /// The page whose entrance is due now, nil when none is.
    private var cue: BookPageKind? {
        let pager = turner.pager, page = pager.current
        // Under a sky that isn't known yet nothing shows, so nothing arrives.
        let isUp = pager.turn == nil && isShown && weather.isKnown
        let subject = BookEntrance.Subject(
            hasTraces: !model.words(on: .us).isBlank, isTodayLit: model.isLit, hasArrivingLetter: model.arrivingLetter != nil
        )
        return BookEntrance.plays(on: page, isUp: isUp, hasPlayed: model.hasEntered(page), isQuiet: model.isHardDay, subject) ? page : nil
    }

    private func arrive(_ page: BookPageKind?) async {
        guard let page else { return }
        // It waits until the page is drawn and the work of opening is over. Without its picture nothing has been seen to
        // arrive, SwiftUI drops an animation that begins with what it moves, and a page the app has no time to draw would
        // jump through it.
        guard await BookFrames.areSteady(once: { turner.touch.drawn.contains(page) }) else { return }
        guard (try? await Task.sleep(for: .seconds(arrival(on: page).settle))) != nil else { return }
        model.entered(page)
    }

    // MARK: Pictures

    private struct PicturesNeeded: Equatable {
        let pages: [BookPageKind]
        let look: BookLook
        let isUp: Bool
    }

    private var look: BookLook { BookLook(weather, now: BookPages.time()) }

    private func beside(_ kinds: [BookPageKind]) -> [BookPageKind] {
        guard let index = kinds.firstIndex(of: turner.pager.current) else { return [] }
        // The page he looks at comes first: pictures are decoded one at a time.
        return [index, index + 1, index - 1].filter(kinds.indices.contains).map { kinds[$0] }
    }

    /// This page as it is now, then all of it and of the pages beside it, for the hours he may look at. It stops where the
    /// land turns out to be another, which a new task then gets.
    private func holdPictures(_ pages: [BookPageKind]) async {
        guard turner.pager.turn == nil, let page = pages.first else { return }
        let look = look
        var held: [AnyObject] = []
        for scene in page.scenes where !Task.isCancelled { held += await look.pictures(of: scene) }
        for scene in pages.flatMap(\.scenes) where !Task.isCancelled {
            if let pictures = await BookArt.pictures(scene, look.land) { held.append(pictures) }
            if look.isDusted, !Task.isCancelled, let snow = await BookArt.dusting(on: scene) { held.append(snow) }
        }
        // Each step looks for a place clear of the others, which would hold up the page as they come in.
        if pages.contains(.us), look.land == .winterSnow, !Task.isCancelled { await BookTraces.prepare() }
        if pages.contains(.letter), !Task.isCancelled {
            if let room = await BookRoomLook.current.pictures() { held.append(room) }
            for keepsake in Set(model.room.placed.map { BookKeepsake(of: $0.letter) }) where !Task.isCancelled {
                if let thing = await BookArt.pictures(of: keepsake) { held.append(thing) }
            }
        }
        guard !Task.isCancelled else { return }
        pictures = held
        start.pictures = []
    }
}

/// Watches the screen's frames for a moment when the app keeps up with them.
@MainActor
private final class BookFrames {
    private var link: CADisplayLink?
    private var next: CheckedContinuation<CFTimeInterval, Never>?

    /// True after three frames in a row on time, counted from when `isReady`. It waits two seconds more for them at
    /// most, and ten for `isReady`. False without it, or when the task is cancelled.
    static func areSteady(once isReady: () -> Bool) async -> Bool {
        let frames = BookFrames()
        var steady = 0, last = await frames.time()
        let start = last
        var ready: CFTimeInterval?
        while !Task.isCancelled, steady < 3, last - (ready ?? last) < 2, ready != nil || last - start < 10 {
            let now = await frames.time()
            if ready == nil, isReady() { ready = now }
            steady = ready != nil && now - last < 0.04 ? steady + 1 : 0
            last = now
        }
        return ready != nil && !Task.isCancelled
    }

    private func time() async -> CFTimeInterval {
        await withCheckedContinuation { continuation in
            next = continuation
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        link.invalidate()
        next?.resume(returning: link.timestamp)
        next = nil
    }
}

/// Which pictures a page needs now: the land, whether snow falls on it, and the half of the day.
struct BookLook: Equatable {
    let land: BookLand
    /// Snow lies on the pictures of a land without any (`BookDusting`).
    let isDusted: Bool
    let halves: BookHalves

    @MainActor init(_ weather: BookWeatherModel, now: Date) {
        let forecast: BookForecast? = switch weather.state {
        case .none: nil
        case .live(let forecast), .old(let forecast): forecast
        }
        let day = BookDay(now: now, forecast: forecast, hemisphere: weather.hemisphere)
        land = BookDayWords(day).land
        isDusted = land != .winterSnow && day.air(at: day.nowHour).snow > 0
        halves = BookHalves(day: day.light(at: day.nowHour).day)
    }

    @MainActor func pictures(of scene: BookScene) async -> [AnyObject] {
        guard let pictures = await BookArt.pictures(scene, land, halves) else { return [] }
        guard isDusted, !Task.isCancelled, let snow = await BookArt.dusting(on: scene) else { return [pictures] }
        return [pictures, snow]
    }
}

/// What the book opens with: the weather as it was kept, and the first page's picture, which starts to load at launch.
@MainActor
final class BookStart: ObservableObject {
    let weather: BookWeatherModel
    /// Kept here until the book holds its own.
    fileprivate(set) var pictures: [AnyObject] = []

    private let server: URL
    private static var waiting: BookStart?
    private static var isLaunched = false

    init(server: URL) {
        self.server = server
        #if DEBUG
        weather = BookSample.launch?.weather ?? BookWeatherModel(server: server)
        #else
        weather = BookWeatherModel(server: server)
        #endif
    }

    /// Call as the app starts, once it knows what it opens on. Nothing is read or decoded unless that is the book.
    static func launch(for server: URL, opensOnBook: Bool) {
        guard opensOnBook, !isLaunched else { return }
        isLaunched = true
        let start = BookStart(server: server)
        waiting = start
        let look = BookLook(start.weather, now: BookPages.time())
        // The book opens on its first page or its last, and both show the whole scene.
        BookArt.start(on: .wide, look.land, look.halves, isDusted: look.isDusted)
        Task { start.pictures = await look.pictures(of: .wide) }
    }

    /// The one made at launch, or a new one.
    static func take(for server: URL) -> BookStart {
        defer { waiting = nil }
        return waiting.flatMap { $0.server == server ? $0 : nil } ?? BookStart(server: server)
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
