import SwiftUI

/// Today's brief as a stack of cards, swiped left for the next and right for the
/// previous, with "File it" on the last card. "Not for Me" lives in the More menu. Filing stays on the
/// deck when the server files it alone, and opens the session when the agent has work to do, so that
/// work is visible. Copy is English-only (personal fork).
struct DailyDeckView: View {
    @State private var viewModel: DailyDeckViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShowingCalendar = false
    @State private var feedbackCard: DeckCard?
    /// The sealed weeks, shared by the calendar and the page shown after a seal; rebuilt per session
    /// and after each seal, since a model keeps the records it has read.
    @State private var weeks: WeeksModel?
    /// The week just sealed, shown as its page over the deck.
    @State private var sealedWeek: SealedWeek?
    @AppStorage(DailyBriefReminder.enabledKey) private var notifies = false
    /// Good/not-good labels on reflect cards; shown only where the server has labels.
    @State private var labels: LabelsViewModel
    /// Earlier cards to rate, offered on today's closing card; shares `labels`.
    @State private var labelQueue: LabelQueueViewModel
    /// The goal card's live check-ins, read once per screen from the Goals API.
    @State private var goals: GoalsHomeViewModel
    /// The Ask card's live roles, read once per screen from /api/jobs/ask.
    @State private var dailyAsk: DailyAskModel
    /// The search card's interviews and numbers, read once per screen from /api/jobs/pipeline.
    @State private var search: JobPipelineModel
    @Environment(BookModel.self) private var book: BookModel?
    @Environment(FeedbackAvailability.self) private var availability: FeedbackAvailability?
    private let openSession: (String) -> Void

    init(server: URL, openSession: @escaping (String) -> Void, ask: ((String) -> Void)? = nil) {
        let deck = DailyDeckViewModel(server: server)
        deck.askAtlas = ask
        deck.openSession = openSession
        _viewModel = State(initialValue: deck)
        let labels = LabelsViewModel(client: APIClientLabelsAdapter(apiClient: APIClient(baseURL: server)))
        _labels = State(initialValue: labels)
        _labelQueue = State(initialValue: LabelQueueViewModel(
            server: server, deckClient: APIClientDailyDeckAdapter(apiClient: APIClient(baseURL: server)), labels: labels))
        _goals = State(initialValue: GoalsHomeViewModel(
            client: APIClientGoalsAdapter(apiClient: APIClient(baseURL: server)),
            onChange: { GoalsWidgetSync.update(server: server, home: $0) }))
        _dailyAsk = State(initialValue: DailyAskModel(client: APIClientDailyAskAdapter(apiClient: APIClient(baseURL: server))))
        _search = State(initialValue: JobPipelineModel(client: APIClientJobPipelineAdapter(apiClient: APIClient(baseURL: server))))
        self.openSession = openSession
    }

    private var labelsAvailable: Bool { availability?.labelsAvailable == true }
    /// Rate rows show once the server has labels and this screen has read them.
    private var showsLabels: Bool {
        labelsAvailable && labels.isLoaded(feature: LabelKey.dailyDeckFeature)
    }

    var body: some View {
        ZStack { content }
            .hxLoadSwap(loadPhase)
            .environment(showsLabels ? labels : nil)
            .environment(showsLabels && viewModel.date == viewModel.today && !viewModel.isReview ? labelQueue : nil)
            .environment(goals)
            .modifier(DeckHerPause(viewModel: viewModel, goals: goals, book: book))
            .environment(dailyAsk)
            .environment(search)
            .task(id: labelsAvailable) {
                // Every deck's labels in one read, once per screen; a failed read retries on the next appear.
                if labelsAvailable, !showsLabels { try? await labels.load(feature: LabelKey.dailyDeckFeature) }
                if showsLabels { labelQueue.start() }
            }
            .hxNavigationTitle(viewModel.title, subtitle: viewModel.state == .ready ? progressSubtitle : nil)
            .background(Color.hxCanvas.ignoresSafeArea())
            .toolbar {
                if viewModel.workspace != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { isShowingCalendar = true } label: { Image(systemName: "calendar") }
                            .accessibilityLabel(Text(verbatim: "Journal Calendar"))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if viewModel.state == .ready {
                            Section {
                                if case .card(let card) = viewModel.currentPage, card.takesFeedback {
                                    Button { feedbackCard = card } label: {
                                        Label { Text(verbatim: "Not for Me…") } icon: { Image(systemName: "hand.thumbsdown") }
                                    }
                                }
                                if viewModel.skippedCount > 0 {
                                    Button { withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { viewModel.restoreSkipped() } } label: {
                                        Label { Text(verbatim: "Restore Skipped Cards (\(viewModel.skippedCount))") } icon: {
                                            Image(systemName: "arrow.uturn.backward")
                                        }
                                    }
                                }
                            }
                        }
                        Toggle(isOn: Binding(get: { notifies }, set: { on in Task { await DailyBriefReminder.setEnabled(on) } })) {
                            Label { Text(verbatim: "Morning Reminders") } icon: { Image(systemName: "bell") }
                        }
                        Button { Task { await viewModel.reload() } } label: {
                            Label { Text(verbatim: "Reload") } icon: { Image(systemName: "arrow.clockwise") }
                        }
                        if viewModel.workspace != nil {
                            Button { Task { await viewModel.resetWorkspace() } } label: {
                                Label { Text(verbatim: "Change Workspace") } icon: { Image(systemName: "folder") }
                            }
                        }
                        FeedbackMenuItem()
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel(Text(verbatim: "More"))
                }
            }
            .hxKeyboardDoneButton()
            .feedbackContext(feedbackContext)
            // Runs again each time the screen comes back (from a Goal, Brain, Meals or Body page a card
            // opened): the deck, its page and its cards stay, and are read again in place once stale.
            .task {
                if let review = DailyBriefLaunch.take() {
                    await viewModel.show(date: review.date, kind: review.kind)
                } else {
                    await viewModel.appeared()
                }
                await DailyBriefReminder.enableOnFirstOpen()
            }
            .onChange(of: DailyBriefLaunch.shared.pending) { _, request in
                guard request != nil, viewModel.workspace != nil, let review = DailyBriefLaunch.take() else { return }
                Task { await viewModel.show(date: review.date, kind: review.kind) }
            }
            .onChange(of: scenePhase) { _, phase in
                viewModel.scenePhaseChanged(active: phase == .active)
                // Left open overnight, the brief moves on to the new day's deck; a stale deck reads again in place.
                if phase == .active {
                    Task {
                        switch viewModel.state {
                        case .ready: await viewModel.appeared()
                        // Opened before the brief was written, or without a connection: look again.
                        case .noDeck, .failed: if await !viewModel.refreshDay() { await viewModel.load() }
                        case .idle, .loading, .needsWorkspace: await viewModel.refreshDay()
                        }
                    }
                }
            }
            // Time on each card, for the style learner (DeckSignals.usage).
            .onChange(of: viewModel.currentCardID, initial: true) { _, id in viewModel.showCard(id) }
            .onAppear {
                // A brief this device kept is up before the first frame, with no placeholder and no fade; only a
                // cold open shows the placeholder and swaps (DESIGN.md § States, Loading). A review a
                // notification asked for opens from its own read instead.
                if DailyBriefLaunch.shared.pending == nil { withoutAnimation { viewModel.showKeptCopy() } }
                viewModel.screenAppeared()
            }
            .onDisappear { viewModel.screenDisappeared() }
            .onChange(of: viewModel.isTodayFiled, initial: true) { _, filed in
                // Filing today's brief is the answer the 07:30 and 08:45 notifications wait for.
                if filed { Task { await DailyBriefReminder.noteFiled() } }
            }
            .onChange(of: viewModel.isTodayStarted, initial: true) { _, started in
                if started { Task { await DailyBriefReminder.noteStarted() } }
            }
            .onChange(of: viewModel.sessionID, initial: true) {
                weeks = viewModel.makeWeeksModel()
            }
            .sheet(isPresented: $isShowingCalendar) {
                DeckCalendarView(viewModel: viewModel, weeks: weeks) { day, kind in
                    Task { await viewModel.show(date: day, kind: kind) }
                }
            }
            // Presented without the slide: the cover fades itself in over the deck.
            .fullScreenCover(item: $sealedWeek) { week in
                SealedWeekCover(week: week) { reopen in
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { sealedWeek = nil }
                    if let reopen { Task { await viewModel.show(date: reopen, kind: "weekly") } }
                }
            }
    }

    private var feedbackContext: FeedbackContext {
        .dailyDeck(title: viewModel.title, date: viewModel.date, kind: viewModel.kind, page: viewModel.currentPage)
    }

    /// Which of `content`'s branches shows, without its payload: the load swap crossfades once per branch
    /// change, never when a read in place brings new cards.
    private enum LoadPhase { case loading, workspace, noDeck, failed, ready }

    private var loadPhase: LoadPhase {
        switch viewModel.state {
        case .idle, .loading: .loading
        case .needsWorkspace: .workspace
        case .noDeck: .noDeck
        case .failed: .failed
        case .ready: .ready
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            // A day this device hasn't kept yet; a kept one opens from its copy (`DailyDeckViewModel.load`).
            DeckLoadingPlaceholder(name: viewModel.title)
        case .needsWorkspace(let paths):
            workspacePicker(paths)
        case .noDeck:
            ContentUnavailableView {
                Label { Text(verbatim: "No brief yet today") } icon: { Image(systemName: "sun.horizon") }
            } description: {
                Text(verbatim: "Atlas writes it around 5:30 each morning.")
            } actions: {
                Button { Task { await viewModel.load() } } label: { Text(verbatim: "Check Again") }
                if let latest = viewModel.availableDates.first(where: { $0 != viewModel.date }) {
                    Button { Task { await viewModel.show(date: latest) } } label: {
                        Text(verbatim: "Open \(DailyDeckPaths.label(latest))")
                    }
                }
            }
        case .failed(let message):
            HXFailedView(title: "Couldn't load the brief", message: message) {
                Task { await viewModel.load() }
            }
        case .ready:
            deck
        }
    }

    private func workspacePicker(_ paths: [String]) -> some View {
        List {
            Section {
                ForEach(paths, id: \.self) { path in
                    Button { Task { await viewModel.chooseWorkspace(path) } } label: {
                        Text(verbatim: path).font(AppFont.body()).foregroundStyle(Color.hxTextPrimary)
                    }
                }
            } header: {
                Text(verbatim: "Which workspace holds briefs/?")
            }
        }
    }

    /// Where you are in the deck is the header's "3 of 10" and the pips under it; the stack itself
    /// gives VoiceOver Next and Previous Card.
    private var deck: some View {
        VStack(spacing: HXSpace.xs) {
            if viewModel.visiblePages.count > 1 {
                DeckPipsRow(viewModel: viewModel)
                    .padding(.horizontal, HXSpace.gutter)
            }
            DeckStackView(viewModel: viewModel, feedbackCard: $feedbackCard, file: file)
        }
        .padding(.top, HXSpace.xs)
    }

    /// "Oct 9 · 3 of 10 · Filed": which day (when it isn't today), where you are, and whether
    /// it's filed (a v2 weekly review: sealed). The header's subtitle.
    private var progressSubtitle: String {
        var parts: [String] = []
        if viewModel.isReview {
            parts.append(viewModel.reviews.first { $0.date == viewModel.date && $0.kind == viewModel.kind }?.label
                         ?? DailyDeckPaths.label(viewModel.date))
        } else if viewModel.date != viewModel.today {
            parts.append(DailyDeckPaths.label(viewModel.date))
        }
        parts.append("\(viewModel.index + 1) of \(viewModel.visiblePages.count)")
        if viewModel.isFiled { parts.append(DeckCopy.filedStatus(seal: viewModel.isSealedWeekly, edited: viewModel.hasChanges)) }
        if viewModel.isOfflineCopy { parts.append("Offline copy") }
        return parts.joined(separator: " · ")
    }

    private func file() {
        // What is being filed: the user can open another deck while it's in flight.
        let (date, seals) = (viewModel.date, viewModel.isSealedWeekly)
        Task {
            let result = await viewModel.file()
            // A seal rewrites the record, and a model keeps the records it has read: start afresh.
            if seals, result != nil { weeks = viewModel.makeWeeksModel() }
            switch result {
            case .openSession(let sessionID):
                openSession(sessionID)
            case .filed where seals:
                // A sealed week lands on its page.
                guard let weeks else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { sealedWeek = SealedWeek(id: date, model: weeks) }
            default:
                // A filing the server finished stays here: the close card shows it as filed.
                break
            }
        }
    }
}

/// The deck's pips, read from the deck in a view of their own: the screen's other redraws never work them
/// out again, and the row itself redraws only when a pip or the page on top changes (`DeckProgressPips`
/// compares equal otherwise).
private struct DeckPipsRow: View {
    let viewModel: DailyDeckViewModel

    var body: some View {
        DeckProgressPips(
            pips: viewModel.progressPips,
            index: viewModel.index,
            ink: viewModel.currentPage.map { DeckPalette.of($0, inV2Weekly: viewModel.isSealedWeekly).ink }
                ?? Color.hxTextPrimary
        )
        .equatable()
    }
}

/// A week just sealed, and the model its page reads from.
struct SealedWeek: Identifiable {
    /// The week's Sunday.
    let id: String
    let model: WeeksModel
}

/// The page of the week just sealed, over the deck: it fades in, and out again on Done or Edit,
/// with no motion under Reduce Motion. "Your year in weeks" pushes the year grid, where a sealed
/// week opens its page and an unsealed one its deck. `close(reopen)` removes it; `reopen` is the
/// Sunday whose weekly deck to open next, or nil.
private struct SealedWeekCover: View {
    let week: SealedWeek
    let close: (_ reopen: String?) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @State private var path: [WeekRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            WeekPageView(model: week.model, weekEnding: week.id) { fade(reopen: week.id) }
                // The year button floats over the page's foot: the last chips scroll clear of it.
                .contentMargins(.bottom, 72, for: .scrollContent)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { fade(reopen: nil) } label: { Text(verbatim: "Done") }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        NavigationLink(value: WeekRoute.year) {
                            HStack(spacing: 6) {
                                Image(systemName: "square.grid.3x3")
                                Text(verbatim: "Your year")
                            }
                            .padding(.horizontal, 6)
                        }
                        .accessibilityLabel(Text(verbatim: "Your year in weeks"))
                    }
                }
                .navigationDestination(for: WeekRoute.self) { route in
                    switch route {
                    case .year:
                        YearOfWeeksView(model: week.model) { tapped in
                            switch DeckCalendarRoute.for(review: DeckReview(date: tapped, kind: "weekly", isFiled: false),
                                                         records: week.model.recordDates) {
                            case .weekPage(let sealed): path.append(.page(sealed))
                            case .deck(let date, _): fade(reopen: date)
                            }
                        }
                    case .page(let other):
                        WeekPageView(model: week.model, weekEnding: other) { fade(reopen: other) }
                    }
                }
        }
        .opacity(isShown ? 1 : 0)
        .presentationBackground(.clear)
        .onAppear {
            withAnimation(HXMotion.panel(reduceMotion: reduceMotion)) { isShown = true }
        }
    }

    private func fade(reopen: String?) {
        withAnimation(HXMotion.panel(reduceMotion: reduceMotion)) { isShown = false } completion: { close(reopen) }
    }
}

/// A review a notification tap asked for. The Daily Brief screen opens it when it appears, or right
/// away when it is already on screen.
@MainActor
@Observable
final class DailyBriefLaunch {
    struct Request: Equatable {
        let id = UUID()
        let date: String
        let kind: String
    }

    static let shared = DailyBriefLaunch()
    private(set) var pending: Request?

    static func request(date: String, kind: String) {
        shared.pending = Request(date: date, kind: kind)
    }

    static func take() -> Request? {
        defer { shared.pending = nil }
        return shared.pending
    }
}

extension FeedbackContext {
    /// "Daily Deck · Daily Brief · <card title>" on a card; the deck alone elsewhere. State
    /// names the deck file (`slot`, "<date>.<kind>") and the page on display (`card`).
    static func dailyDeck(title: String, date: String, kind: String, page: DeckPage?) -> FeedbackContext {
        var cardTitle: String?
        if case .card(let card) = page { cardTitle = card.title }
        return FeedbackContext(
            feature: "Daily Deck", screen: title, item: cardTitle,
            state: ["slot": "\(date).\(kind)", "card": page?.id])
    }
}

/// The Brief's first frame on a day this device hasn't kept: one card where the stack's top card
/// will land, with the opener's shape in static lines. Never animates (DESIGN.md § Motion, Loading).
private struct DeckLoadingPlaceholder: View {
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Capsule()
                .fill(Color(.tertiarySystemFill))
                .frame(width: 120, height: 12)
            HXPlaceholderLines(trailingInsets: [0, 40])
            HXPlaceholderLines(trailingInsets: [0, 0, 28, 120])
                .padding(.top, 8)
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .hxCardSurface(.summary)
        .padding(.vertical, 12)
        .padding(.bottom, 16)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Loading \(name)"))
    }
}

/// Keeps the deck to what he chose about pages about her.
private struct DeckHerPause: ViewModifier {
    let viewModel: DailyDeckViewModel
    let goals: GoalsHomeViewModel
    let book: BookModel?

    func body(content: Content) -> some View {
        content
            .onChange(of: book?.isHerPaused, initial: true) { _, isPaused in viewModel.pauseHer(isPaused == true) }
            // An older Mac says nothing of it, and hides nothing.
            .onChange(of: book?.book?.herPaused != nil && book?.isHerPauseHeard == false, initial: true) { _, isUnheard in
                viewModel.isHerPauseHeard = !isUnheard
            }
            .onChange(of: book?.book?.herPaused == true, initial: true) { _, isServed in viewModel.isHerPauseServed = isServed }
            // The Mac may have written the deck anew, with something else in her place.
            .onChange(of: book?.book?.herPaused) { before, isPaused in
                guard before != nil || isPaused == true else { return }
                Task { await viewModel.herPauseWasHeard() }
                Task { await goals.load() }
            }
            // This phone's copy of a deck may have what the pause hides.
            .task { await book?.syncIfOff() }
            .task(id: viewModel.pausedReminders) { await viewModel.setPausedReminders() }
    }
}
