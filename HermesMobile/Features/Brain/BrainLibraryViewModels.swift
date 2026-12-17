import Foundation
import Observation
import SwiftData

/// Where a Brain screen keeps its offline copy: the active server plus a SwiftData
/// context. A nil context turns caching off (tests, previews). Cache failures never
/// surface; a missing or unreadable copy is just a miss.
@MainActor
struct BrainCacheHandle {
    let server: URL
    let context: ModelContext?

    func store<T: Encodable>(_ value: T, kind: String, id: String) {
        guard let context else { return }
        try? BrainCache.store(value, server: server, kind: kind, id: id, in: context)
    }

    func load<T: Decodable>(_ type: T.Type, kind: String, id: String) -> T? {
        guard let context else { return nil }
        return (try? BrainCache.load(type, server: server, kind: kind, id: id, in: context)) ?? nil
    }
}

/// How a failed fetch is treated: a 404 means the server has no such Brain
/// content; anything else is a network-style failure that may fall back to the cache.
private func brainIsNotFound(_ error: Error) -> Bool {
    if let apiError = error as? APIError { return apiError.isNotFound }
    return false
}

/// The module grid.
@MainActor
@Observable
final class BrainHomeViewModel {
    private(set) var state: BrainLoadState<[BrainModule]> = .loading
    private(set) var modules: [BrainModule] = []
    /// The daily deck. Best effort: empty on a server without the home route, and a failed
    /// refresh keeps what was shown.
    private(set) var home = BrainHome()
    /// Each bite's words, parsed once per deck: `CardStack` rebuilds its top cards on every drag frame.
    private(set) var biteTexts: [BrainBite.ID: BrainBiteText] = [:]
    private(set) var isShowingCachedCopy = false
    /// The deck couldn't load and none is shown, so the review says so instead of "Nothing to review".
    private(set) var deckFailed = false
    /// True once a deck fetch has answered (a deck, none, or a failure). Until then an empty deck is
    /// still loading, which the review shows as its placeholder, not as "Nothing to review today".
    private(set) var deckSettled = false
    /// The last "Ten more" failed; the summary card says so, and the button tries again.
    private(set) var dealMoreFailed = false
    /// When modules and the deck last both landed; `refreshIfStale` skips the network until it ages.
    private var lastLoaded: Date?

    /// The deck's pages: the bites, then a summary once there are any.
    var reviewPages: [BrainReviewPage] {
        home.bites.isEmpty ? [] : home.bites.map(BrainReviewPage.bite) + [.summary]
    }

    /// The page the review pager shows. Setting it saves the position for this server and day.
    var reviewIndex = 0 {
        didSet {
            guard reviewIndex != oldValue else { return }
            persistPosition()
        }
    }

    private let client: any BrainDataClient
    private let cache: BrainCacheHandle
    private let onAPIError: (Error) -> Void
    private let reviewStore: BrainReviewStore
    private let today: () -> String
    /// The batch `home` holds, which is what the saved position refers to.
    private var currentBatch = 0
    /// The day the shown batch was dealt for: the server's day when it says, else the phone's. A deck
    /// left open overnight keeps saving under it.
    private(set) var deckDay: String?
    /// The phone's day of the last load, which is what "a new day" is measured against.
    private var loadedOn: String?

    /// True once a deck is on screen and the day has moved on: the screen should `load()` again.
    var needsNewDay: Bool { loadedOn.map { $0 != today() } ?? false }

    init(client: any BrainDataClient, cache: BrainCacheHandle, onAPIError: @escaping (Error) -> Void = { _ in },
         reviewStore: BrainReviewStore = BrainReviewStore(), today: @escaping () -> String = BrainReviewStore.today) {
        self.client = client
        self.cache = cache
        self.onAPIError = onAPIError
        self.reviewStore = reviewStore
        self.today = today
    }

    /// Bumped by every `load()` and `dealMore()`, so an older result never overwrites a newer one.
    private var generation = 0

    /// The saved position, if the user already started `day`'s deck.
    private func saved(on day: String) -> BrainReviewPosition? {
        guard let saved = reviewStore.position(for: cache.server), saved.day == day else { return nil }
        return saved
    }

    private func persistPosition() {
        reviewStore.save(BrainReviewPosition(day: deckDay ?? today(), batch: currentBatch, index: reviewIndex), for: cache.server)
    }

    /// Shows `deck` as `batch` of `day`, landing on `index` or the nearest page that exists.
    private func show(_ deck: BrainHome, day: String, batch: Int, index: Int) {
        if deck != home {
            biteTexts = Dictionary(deck.bites.map { ($0.id, BrainBiteText(bite: $0)) }, uniquingKeysWith: { first, _ in first })
        }
        home = deck
        deckDay = day
        currentBatch = batch
        reviewIndex = min(max(index, 0), max(reviewPages.count - 1, 0))
    }

    private static func attempt<T>(_ body: () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await body()) } catch { return .failure(error) }
    }

    /// What the home's appear calls: a full `load()` once the last one is a few minutes old or
    /// the day has moved on, else just the review position, which the Review screen may have moved.
    func refreshIfStale(now: Date = .now, maxAge: TimeInterval = 300) async {
        if let lastLoaded, now.timeIntervalSince(lastLoaded) < maxAge, !needsNewDay {
            syncPosition()
            return
        }
        await load()
    }

    /// Picks up the position the Review screen saved for the shown deck.
    func syncPosition() {
        guard let day = deckDay, let saved = saved(on: day), saved.batch == currentBatch else { return }
        reviewIndex = min(max(saved.index, 0), max(reviewPages.count - 1, 0))
    }

    /// Shows the device's copy of the module list while none is on screen, so the home opens on it
    /// instead of a placeholder. The fetch that follows replaces it; only a failed one says it's a saved copy.
    func showSavedCopy() {
        guard modules.isEmpty, let cached = cache.load([BrainModule].self, kind: "modules", id: ""), !cached.isEmpty
        else { return }
        modules = cached
        state = .loaded(cached)
    }

    /// The batch to ask for: today's saved one, or, when the last deck came from a server whose
    /// day differs from the phone's, the one saved under that day.
    private func batchToLoad(on day: String) -> Int {
        let servedElsewhere = deckDay != nil && deckDay != loadedOn ? deckDay.flatMap { saved(on: $0) } : nil
        return (saved(on: day) ?? servedElsewhere)?.batch ?? 0
    }

    /// Shows the device's copy of today's deck while none is on screen, so the review (and the zoom
    /// into it) opens on its cards instead of a placeholder. The fetch that follows replaces it.
    func showSavedDeck() {
        let day = today()
        showSavedDeck(day: day, batch: batchToLoad(on: day))
    }

    private func showSavedDeck(day: String, batch: Int) {
        guard home.isEmpty, let cached = cache.load(BrainHome.self, kind: "home", id: "\(day)-\(batch)") else { return }
        show(cached, day: cached.day ?? day, batch: batch, index: saved(on: cached.day ?? day)?.index ?? 0)
        loadedOn = day
    }

    func load() async {
        generation += 1
        let token = generation
        if modules.isEmpty {
            showSavedCopy()
            if modules.isEmpty { state = .loading }
        }
        let day = today()
        let batch = batchToLoad(on: day)
        showSavedDeck(day: day, batch: batch)
        let client = self.client
        async let fetchedHome = Self.attempt { try await client.home(batch: batch) }
        var modulesLanded = false
        do {
            let fetched = try await client.modules()
            guard !Task.isCancelled, token == generation else { return }
            // The saved copy usually matches; leave the screen alone when it does.
            if fetched != modules {
                modules = fetched
                state = .loaded(fetched)
            } else if state.phase != .loaded {
                state = .loaded(fetched)
            }
            isShowingCachedCopy = false
            modulesLanded = true
            cache.store(fetched, kind: "modules", id: "")
        } catch is CancellationError {
            return  // The screen went away; nothing to update.
        } catch {
            guard !Task.isCancelled, token == generation else { return }
            if brainIsNotFound(error) {
                state = .unavailable
            } else if !modules.isEmpty {
                // The saved copy shown while it loaded, or the last list: either way no longer current.
                isShowingCachedCopy = true
            } else {
                state = .failed(error.localizedDescription)
            }
            onAPIError(error)
        }
        // The deck stands on its own: it shows even when the module list failed.
        let homeResult = await fetchedHome
        guard !Task.isCancelled, token == generation else { return }
        deckSettled = true
        switch homeResult {
        case .success(let loadedHome):
            // Read the position now, not before the fetch, so a swipe made while it ran wins. It is
            // saved under the server's day, so a phone in another time zone keeps its place.
            let served = loadedHome.day ?? day
            let position = saved(on: served).flatMap { $0.batch == batch ? $0.index : nil } ?? 0
            show(loadedHome, day: served, batch: batch, index: position)
            loadedOn = day
            cache.store(loadedHome, kind: "home", id: "\(day)-\(batch)")
            deckFailed = false
            if modulesLanded { lastLoaded = .now }
        case .failure(let error):
            // A server without the home route has no deck to miss; a failure with a deck shown keeps it.
            deckFailed = !brainIsNotFound(error) && !(error is CancellationError) && home.isEmpty
        }
    }

    /// "Deal me more": the next batch of ten, from the first page. A failed fetch keeps the
    /// current batch and position, and says so on the summary card.
    func dealMore() async {
        generation += 1
        let token = generation
        let batch = currentBatch + 1
        let day = deckDay ?? today()
        dealMoreFailed = false
        do {
            let more = try await client.home(batch: batch)
            guard !Task.isCancelled, token == generation else { return }
            show(more, day: day, batch: batch, index: 0)
            persistPosition()
            cache.store(more, kind: "home", id: "\(day)-\(batch)")
        } catch {
            guard !Task.isCancelled, token == generation, !(error is CancellationError) else { return }
            dealMoreFailed = true
            onAPIError(error)
        }
    }
}

/// One module's browsable list, with tag filtering and cursor paging.
@MainActor
@Observable
final class BrainListViewModel {
    let module: BrainModuleID
    private(set) var state: BrainLoadState<BrainList> = .loading
    private(set) var list: BrainList? {
        didSet {
            revision += 1
            guard module == .people else { return }
            everyone = BrainListLayout.uniqueItems(list?.items ?? [])
            peopleRelationships = BrainPeopleLayout.relationships(everyone)
        }
    }
    /// Bumped whenever `list` changes, so views can keep what they derive from it until it moves.
    private(set) var revision = 0
    /// People only: the list's people, each once, and their relationship types with counts, built once per page.
    private(set) var everyone: [BrainItem] = []
    private(set) var peopleRelationships: [BrainPeopleLayout.Relationship] = []
    /// Journal only: the calendar's days, grown as each older page lands.
    private(set) var journal = BrainJournalIndex()
    private(set) var isShowingCachedCopy = false
    /// True while `list` is the device's saved copy rather than a page the server sent: shown while the
    /// first fetch runs, and kept when it fails. Paging waits for a live list.
    private var listIsSaved = false
    /// True once a first-page fetch has answered (live or failed). A load cancelled before then leaves
    /// it false, so the screen loads again on its next appear even with the saved copy showing.
    private(set) var hasFetched = false
    private(set) var isLoadingMore = false
    /// True while a first-page load is in flight; `loadMore` waits it out.
    private(set) var isLoading = false
    /// True when the last `loadMore` failed; cleared by the next attempt, `load()` or a tag change.
    private(set) var loadMoreFailed = false
    /// Counts finished first-page loads, so background paging that a reload cut short can restart.
    private(set) var loads = 0

    /// Setting a different tag drops the paging state and reloads.
    var selectedTag: String? {
        didSet {
            guard selectedTag != oldValue else { return }
            tagReloadTask?.cancel()
            // Drop the old tag's list and cursor so nothing can page or merge into it.
            generation += 1
            list = nil
            state = .loading
            isShowingCachedCopy = false
            listIsSaved = false
            hasFetched = false
            isLoadingMore = false
            loadMoreFailed = false
            isLoading = true
            tagReloadTask = Task { [weak self] in await self?.load() }
        }
    }

    private let client: any BrainDataClient
    private let cache: BrainCacheHandle
    private let onAPIError: (Error) -> Void
    private var tagReloadTask: Task<Void, Never>?
    /// Bumped by every `load()`, so a superseded load or page never writes back.
    private var generation = 0

    /// `tag` opens the list already filtered to it.
    init(module: BrainModuleID, tag: String? = nil, client: any BrainDataClient, cache: BrainCacheHandle,
         onAPIError: @escaping (Error) -> Void = { _ in }) {
        self.module = module
        self.selectedTag = tag
        self.client = client
        self.cache = cache
        self.onAPIError = onAPIError
    }

    /// Waits for a reload started by changing `selectedTag`.
    func settled() async { await tagReloadTask?.value }

    private var cacheKind: String { "list:\(module.rawValue)" }

    /// Shows the device's copy of the first page while nothing is on screen, so the list opens on it
    /// instead of a placeholder. The fetch that follows replaces it; only a failed one says it's a saved copy.
    func showSavedCopy() {
        guard list == nil, let cached = cache.load(BrainList.self, kind: cacheKind, id: selectedTag ?? "") else { return }
        apply(cached, saved: true)
    }

    func load() async {
        generation += 1
        let token = generation
        isLoadingMore = false
        loadMoreFailed = false
        isLoading = true
        defer { if token == generation { isLoading = false } }
        let tag = selectedTag
        if list == nil {
            showSavedCopy()
            if list == nil { state = .loading }
        }
        do {
            let fetched = try await client.list(module: module, tag: tag, cursor: nil)
            guard !Task.isCancelled, token == generation else { return }
            isLoading = false
            hasFetched = true
            apply(fetched, saved: false)
            cache.store(fetched, kind: cacheKind, id: tag ?? "")
        } catch is CancellationError {
            // The screen went away; nothing to update.
        } catch {
            guard !Task.isCancelled, token == generation else { return }
            isLoading = false
            hasFetched = true
            if list != nil, !listIsSaved, !brainIsNotFound(error) {
                // A failed refresh keeps the pages already shown rather than dropping to the cache.
                loads += 1
            } else if brainIsNotFound(error) {
                state = .unavailable
            } else if list != nil {
                // The saved copy shown while it loaded stays, now marked as one.
                isShowingCachedCopy = true
                loads += 1
            } else {
                state = .failed(error.localizedDescription)
            }
            onAPIError(error)
        }
    }

    /// Appends the next page; a no-op without a cursor, while a page is in flight,
    /// or while a first-page load is running.
    func loadMore() async {
        guard !isLoading, !isLoadingMore, !listIsSaved,
              let cursor = list?.nextCursor else { return }
        let token = generation
        isLoadingMore = true
        loadMoreFailed = false
        defer { if token == generation { isLoadingMore = false } }
        do {
            let page = try await client.list(module: module, tag: selectedTag, cursor: cursor)
            guard !Task.isCancelled, token == generation, let current = list else { return }
            let merged = Self.merge(current, page)
            if module == .journal { journal.add(page.items) }
            list = merged
            state = .loaded(merged)
        } catch {
            guard token == generation, !(error is CancellationError), !Task.isCancelled else { return }
            loadMoreFailed = true
            onAPIError(error)
        }
    }

    /// Shows `value`, a live first page or the saved copy. A live page matching the saved copy
    /// leaves the screen alone; `loads` still moves so paging starts from the live cursor.
    private func apply(_ value: BrainList, saved: Bool) {
        if value != list || state.phase != .loaded {
            if module == .journal { journal = BrainJournalIndex(items: value.items) }
            list = value
            state = .loaded(value)
        }
        listIsSaved = saved
        isShowingCachedCopy = false
        loads += 1
    }

    private static func merge(_ first: BrainList, _ next: BrainList) -> BrainList {
        var groups = first.groups
        for group in next.groups {
            if let index = groups.firstIndex(where: { $0.title == group.title }) {
                groups[index] = BrainGroup(title: group.title, ids: groups[index].ids + group.ids,
                                           total: group.total ?? groups[index].total)
            } else {
                groups.append(group)
            }
        }
        return BrainList(
            items: first.items + next.items,
            tags: first.tags.isEmpty ? next.tags : first.tags,
            groups: groups,
            nextCursor: next.nextCursor
        )
    }
}

/// Debounced cross-module search. Each query change cancels the previous task, so a
/// stale response can never replace a newer one.
@MainActor
@Observable
final class BrainSearchViewModel {
    private(set) var result: BrainSearchResult?
    private(set) var isSearching = false
    private(set) var didFail = false

    var query = "" {
        didSet { if query != oldValue { restart() } }
    }
    var moduleFilter: BrainModuleID? {
        didSet { if moduleFilter != oldValue { restart() } }
    }

    private let client: any BrainDataClient
    private let debounce: Duration
    private let onAPIError: (Error) -> Void
    private var searchTask: Task<Void, Never>?

    init(client: any BrainDataClient, debounce: Duration = .milliseconds(250),
         onAPIError: @escaping (Error) -> Void = { _ in }) {
        self.client = client
        self.debounce = debounce
        self.onAPIError = onAPIError
    }

    /// Waits for the current search, if any.
    func settled() async { await searchTask?.value }

    /// Cancels in-flight work; call when the screen disappears.
    func cancel() {
        searchTask?.cancel()
        searchTask = nil
        isSearching = false
    }

    /// Re-runs the current query (if it is long enough); call when the screen
    /// reappears after `cancel()`. Any shown result stays until the new one lands.
    func resume() { restart() }

    private func restart() {
        searchTask?.cancel()
        didFail = false
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            searchTask = nil
            result = nil
            isSearching = false
            return
        }
        isSearching = true
        let filter = moduleFilter
        searchTask = Task { [weak self, client, debounce, onAPIError] in
            do {
                try await Task.sleep(for: debounce)
                try Task.checkCancellation()
                let found = try await client.search(query: trimmed, module: filter)
                guard !Task.isCancelled, let self else { return }
                self.result = found
                self.isSearching = false
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.result = nil
                self.didFail = true
                self.isSearching = false
                onAPIError(error)
            }
        }
    }
}

/// One Brain page, optionally placed in a hub the reader is paging through.
@MainActor
@Observable
final class BrainPageViewModel {
    let module: BrainModuleID
    let id: String
    /// The hub the reader was paging through, so the server keeps the page in it.
    let hub: String?
    private(set) var state: BrainLoadState<BrainPage> = .loading
    private(set) var page: BrainPage? {
        // A page is laid out and parsed here, once per load, not on every reader render.
        didSet {
            var laidOut = page.flatMap { page in page.person.map { BrainPersonPage(page: page, person: $0, today: Date()) } }
            // The first page the server sends after a logged catch-up: what it brought lands on the timeline.
            if let before = timelineBeforeLog, let timeline = laidOut?.layout.timeline {
                for id in BrainPersonLayout.landed(timeline, since: before) { landedRows[id] = landedWrites }
                timelineBeforeLog = nil
            }
            laidOut?.landed = landedRows
            person = laidOut
            readerLayout = page.map { BrainReaderPageLayout(page: $0, person: person) }
        }
    }
    private(set) var person: BrainPersonPage?
    private(set) var readerLayout: BrainReaderPageLayout?
    private(set) var isShowingCachedCopy = false
    private(set) var isMissing = false
    /// True once a fetch has answered (live or failed). A load cancelled before then leaves it false, so
    /// the reader loads again on its next appear even with the saved copy showing.
    private(set) var hasFetched = false

    private let client: any BrainDataClient
    private let cache: BrainCacheHandle
    private let onAPIError: (Error) -> Void

    init(module: BrainModuleID, id: String, hub: String? = nil, client: any BrainDataClient,
         cache: BrainCacheHandle, onAPIError: @escaping (Error) -> Void = { _ in }) {
        self.module = module
        self.id = id
        self.hub = hub
        self.client = client
        self.cache = cache
        self.onAPIError = onAPIError
    }

    /// A story page's photo; nil when it can't load (the frame keeps its placeholder).
    func photoData(id: String) async -> Data? {
        try? await client.photoData(id: id)
    }

    /// The same client and cache for another page in the hub (the pager's next or previous).
    func sibling(module: BrainModuleID, id: String, hub: String?) -> BrainPageViewModel {
        BrainPageViewModel(module: module, id: id, hub: hub, client: client, cache: cache, onAPIError: onAPIError)
    }

    /// The pager's next or previous page (or a journal day's neighbour, which has no hub), loaded; nil
    /// when it couldn't load (offline with no saved copy, or gone), so the reader keeps the page it is
    /// on instead of an error screen.
    func loadedSibling(module: BrainModuleID, id: String, hub: String?) async -> BrainPageViewModel? {
        let next = sibling(module: module, id: id, hub: hub)
        await next.load()
        return next.page == nil ? nil : next
    }

    /// Bumped by every `load()`, so an older failure never overwrites a newer success.
    private var generation = 0

    /// Counts the writes the server has taken from this page (a catch-up, a facts edit). The reader
    /// plays its success haptic as this grows, so it marks the write landing, never the tap.
    private(set) var landedWrites = 0
    /// The timeline as it stood when a catch-up was logged, until the next page the server sends is
    /// compared with it (the reload that follows, or a later one if that reload failed).
    private var timelineBeforeLog: [BrainPersonLayout.Entry]?
    /// The timeline entries logged catch-ups brought while this page was open, each with the write
    /// (`landedWrites`) that brought it. Kept so a row's identity holds across later refreshes.
    private var landedRows: [BrainPersonLayout.Entry.ID: Int] = [:]
    /// The reload a logged catch-up started; `settled()` waits for it.
    private var logReloadTask: Task<Void, Never>?

    /// Waits for the reload a logged catch-up started.
    func settled() async { await logReloadTask?.value }

    /// Logs a catch-up to this person. Returns as soon as the server has written it (the caller closes
    /// its sheet), then reloads the page behind it so the note lands on the timeline and "seen" and the
    /// rhythm show it. Nothing is added before the server answers. Throws when the server didn't write
    /// it; the caller keeps the words so nothing is lost.
    func logCatchUp(_ text: String, kind: BrainPersonLogRequest.Kind, today: Date = Date()) async throws -> BrainPersonLogResult {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let day = calendar.dateComponents([.year, .month, .day], from: today)
        let date = String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
        let result = try await client.logPerson(BrainPersonLogRequest(id: id, text: text, kind: kind, date: date))
        landedWrites += 1
        logReloadTask?.cancel()
        // A note the vault held back wrote nothing to the page, so nothing lands.
        timelineBeforeLog = result.held ? nil : person?.layout.timeline ?? []
        logReloadTask = Task { [weak self] in await self?.load() }
        return result
    }

    /// The values the last facts save replaced, while it can still be undone.
    private(set) var factsUndo: BrainPersonFactsChange?

    /// Saves the facts that changed to this person's page, then reloads it. Throws when the server
    /// didn't write them (its reason for a value it refused); the sheet keeps his edits.
    func saveFacts(_ change: BrainPersonFactsChange) async throws {
        guard !change.isEmpty else { return }
        let result = try await client.savePersonFacts(BrainPersonFactsRequest(id: id, change: change))
        landedWrites += 1
        factsUndo = result.previous.isEmpty ? nil : result.previous
        await load()
    }

    /// Puts back what the last save replaced. Throws when the server didn't; the offer stays so he can retry.
    func undoFacts() async throws {
        guard let previous = factsUndo else { return }
        _ = try await client.savePersonFacts(BrainPersonFactsRequest(id: id, change: previous))
        factsUndo = nil
        await load()
    }

    /// Ends the Undo offer.
    func dismissFactsUndo() { factsUndo = nil }

    /// The page's saved copy is per hub: one opened while paging a hub carries that hub's trail and
    /// pager, which must not show when the same page is opened from search.
    private var cacheID: String { hub.map { "\(id)#hub=\($0)" } ?? id }

    /// Shows the device's copy of the page while none is on screen, so the reader (and the zoom into it)
    /// opens on the page instead of a placeholder. In a hub, its own copy first, then the page's plain
    /// copy; outside one, never a hub's. The fetch that follows replaces it; only a failed one says it's
    /// a saved copy.
    func showSavedCopy() {
        guard page == nil,
              let cached = cache.load(BrainPage.self, kind: "page", id: cacheID)
                ?? (hub == nil ? nil : cache.load(BrainPage.self, kind: "page", id: id))
        else { return }
        page = cached
        state = .loaded(cached)
    }

    func load() async {
        generation += 1
        let token = generation
        if page == nil {
            showSavedCopy()
            if page == nil { state = .loading }
        }
        do {
            let fetched = try await client.page(module: module, id: id, hub: hub)
            guard !Task.isCancelled, token == generation else { return }
            // The saved copy usually matches; leave the page and its layout alone when it does.
            if fetched != page {
                page = fetched
                state = .loaded(fetched)
            } else if state.phase != .loaded {
                state = .loaded(fetched)
            }
            // The server answered: whatever a logged catch-up brought has landed (`page`'s didSet), and
            // a page that came back unchanged brought nothing, so a later refresh lands nothing either.
            timelineBeforeLog = nil
            isShowingCachedCopy = false
            isMissing = false
            hasFetched = true
            cache.store(fetched, kind: "page", id: cacheID)
        } catch is CancellationError {
            // The screen went away; nothing to update.
        } catch {
            guard !Task.isCancelled, token == generation else { return }
            let notFound = brainIsNotFound(error)
            isMissing = notFound
            hasFetched = true
            if page != nil {
                // The saved copy shown while it loaded, or the last page: either way no longer current.
                isShowingCachedCopy = true
            } else if notFound {
                state = .failed(String(localized: "This page moved or was removed"))
            } else {
                state = .failed(error.localizedDescription)
            }
            onAPIError(error)
        }
    }
}
