import SwiftData
import XCTest
import Foundation
@testable import HermesMobile

@MainActor
final class BrainViewModelTests: XCTestCase {
    // MARK: - Frontmatter (shared with the Daily Deck journal reader)

    func testFrontmatterIsStrippedFromTheNote() {
        let note = "---\ntype: person\nname: Kevin Tam\n---\n# Kevin Tam\n\nRelationship: Friend\n"
        XCTAssertEqual(DailyDeckJournal.strippingFrontmatter(note), "# Kevin Tam\n\nRelationship: Friend")
    }

    func testNoteWithoutFrontmatterIsUnchanged() {
        let note = "# James Lilley\n\n---\n\nNotes"
        XCTAssertEqual(DailyDeckJournal.strippingFrontmatter(note), note)
    }

    // MARK: - Library view models

    private func makeCache(server: URL = URL(string: "https://a.example")!) throws -> BrainCacheHandle {
        let container = try ModelContainer(
            for: CachedBrainEntry.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return BrainCacheHandle(server: server, context: ModelContext(container))
    }

    private let samplePage = BrainPage(item: BrainItem(module: .wiki, id: "p1", title: "Page One"), content: "Body")

    func testSearchDebouncesAndCancelsStaleQueries() async {
        let client = FakeBrainClient()
        let viewModel = BrainSearchViewModel(client: client, debounce: .zero)
        viewModel.query = "ma"
        viewModel.query = "mar"
        viewModel.query = "marc"
        await viewModel.settled()
        XCTAssertEqual(client.searchQueries, ["marc"])
        XCTAssertNotNil(viewModel.result)
        XCTAssertFalse(viewModel.isSearching)
    }

    func testShortQueryMakesNoCall() async {
        let client = FakeBrainClient()
        let viewModel = BrainSearchViewModel(client: client, debounce: .zero)
        viewModel.query = "marc"
        await viewModel.settled()
        viewModel.query = " m "
        await viewModel.settled()
        XCTAssertEqual(client.searchQueries, ["marc"])
        XCTAssertNil(viewModel.result)
        XCTAssertFalse(viewModel.isSearching)
    }

    func testPageFallsBackToCacheWhenOffline() async throws {
        let cache = try makeCache()
        try BrainCache.store(samplePage, server: cache.server, kind: "page", id: "p1", in: try XCTUnwrap(cache.context))
        let client = FakeBrainClient()
        client.pageResult = .failure(URLError(.notConnectedToInternet))
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: cache, onAPIError: { _ in })
        await viewModel.load()
        XCTAssertEqual(viewModel.state, .loaded(samplePage))
        XCTAssertTrue(viewModel.isShowingCachedCopy)
        XCTAssertEqual(viewModel.page, samplePage)
    }

    func testAPageSavedInAHubIsNotTheCopyOpenedOutsideIt() async throws {
        let cache = try makeCache()
        let client = FakeBrainClient()
        client.pageResult = .success(samplePage)
        await BrainPageViewModel(module: .wiki, id: "p1", hub: "hubs/ai.md", client: client, cache: cache, onAPIError: { _ in }).load()
        client.pageResult = .failure(URLError(.notConnectedToInternet))
        let outside = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: cache, onAPIError: { _ in })
        await outside.load()
        XCTAssertNil(outside.page, "the hub's copy carries its trail and pager")
        let inside = BrainPageViewModel(module: .wiki, id: "p1", hub: "hubs/ai.md", client: client, cache: cache, onAPIError: { _ in })
        await inside.load()
        XCTAssertEqual(inside.page, samplePage)
    }

    func testTheReviewPositionIsKeptUnderTheServersDay() async {
        let store = makeReviewStore()
        let client = FakeBrainClient()
        // The phone is already on the 14th; the server is still dealing the 13th's deck.
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 0, hasMore: true, day: "2026-10-13"))
        let viewModel = makeReviewModel(client: client, store: store)
        await viewModel.load()
        XCTAssertEqual(viewModel.deckDay, "2026-10-13")
        XCTAssertFalse(viewModel.needsNewDay)
        viewModel.reviewIndex = 5
        XCTAssertEqual(store.position(for: reviewServer), BrainReviewPosition(day: "2026-10-13", batch: 0, index: 5))
        await viewModel.load()
        XCTAssertEqual(viewModel.reviewIndex, 5, "a reload lands where the server's day left off")
    }

    func testPageOfflineWithoutCacheFails() async throws {
        let client = FakeBrainClient()
        client.pageResult = .failure(URLError(.notConnectedToInternet))
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: try makeCache(), onAPIError: { _ in })
        await viewModel.load()
        guard case .failed = viewModel.state else { return XCTFail("Expected failure, got \(viewModel.state)") }
    }

    func testSuccessfulPageIsCachedAndNotMarkedCached() async throws {
        let cache = try makeCache()
        let client = FakeBrainClient()
        client.pageResult = .success(samplePage)
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: cache, onAPIError: { _ in })
        await viewModel.load()
        XCTAssertFalse(viewModel.isShowingCachedCopy)
        XCTAssertEqual(try BrainCache.load(BrainPage.self, server: cache.server, kind: "page", id: "p1", in: try XCTUnwrap(cache.context)), samplePage)
    }

    func testLoggingACatchUpWritesItThenReloadsThePage() async throws {
        let client = FakeBrainClient()
        client.pageResult = .success(BrainPage(item: BrainItem(module: .people, id: "crm/contacts/Dara.md", title: "Dara"),
                                               person: BrainPerson()))
        let viewModel = BrainPageViewModel(module: .people, id: "crm/contacts/Dara.md", client: client,
                                           cache: try makeCache(), onAPIError: { _ in })
        await viewModel.load()
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .current
        let today = try XCTUnwrap(utc.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 23, minute: 30)))
        _ = try await viewModel.logCatchUp("Drinks Friday?", kind: .texted, today: today)
        XCTAssertEqual(client.logged, [BrainPersonLogRequest(id: "crm/contacts/Dara.md", text: "Drinks Friday?",
                                                             kind: .texted, date: "2026-10-31")])
        XCTAssertEqual(viewModel.landedWrites, 1, "the success haptic's count moves as the server takes the note")
        await viewModel.settled()
        XCTAssertEqual(client.pageCalls.count, 2, "the page reloads with the new note")

        client.logResult = .failure(URLError(.notConnectedToInternet))
        do {
            _ = try await viewModel.logCatchUp("Coffee", kind: .note)
            XCTFail("a failed log throws, so the sheet keeps his words")
        } catch {}
        await viewModel.settled()
        XCTAssertEqual(client.pageCalls.count, 2, "nothing written, nothing to reload")
        XCTAssertEqual(viewModel.landedWrites, 1, "and nothing landed")
    }

    private func personPage(_ encounters: [BrainEncounter]) -> BrainPage {
        BrainPage(item: BrainItem(module: .people, id: "crm/contacts/Dara.md", title: "Dara"),
                  person: BrainPerson(encounters: encounters))
    }

    func testALoggedCatchUpLandsOnTheTimelineOnlyOnceTheServersPageHasIt() async throws {
        let client = FakeBrainClient()
        let old = BrainEncounter(id: "2026-10-01#0", date: "2026-10-01", title: "Dinner")
        client.pageResult = .success(personPage([old]))
        let viewModel = BrainPageViewModel(module: .people, id: "crm/contacts/Dara.md", client: client,
                                           cache: try makeCache(), onAPIError: { _ in })
        await viewModel.load()
        XCTAssertEqual(viewModel.person?.landed, [:], "a plain load lands nothing")

        let new = BrainEncounter(id: "2026-10-31#0", date: "2026-10-31", bullets: ["Coffee by the park"])
        client.pageResult = .success(personPage([new, old]))
        let gate = Gate()
        client.pageGate = gate
        _ = try await viewModel.logCatchUp("Coffee by the park", kind: .note)
        // The server has the note, but the page that shows it hasn't come back: no row is made up meanwhile.
        XCTAssertEqual(viewModel.landedWrites, 1)
        XCTAssertEqual(viewModel.person?.layout.timeline.map(\.id), ["2026-10-01#0"])
        gate.open()
        await viewModel.settled()
        XCTAssertEqual(viewModel.person?.layout.timeline.map(\.id), ["2026-10-31#0", "2026-10-01#0"])
        XCTAssertEqual(viewModel.person?.landed, ["2026-10-31#0": 1], "only the new note's row lands")

        // A later refresh that brings another note is a plain load: nothing more lands, and the row
        // that did keeps its identity.
        client.pageGate = nil
        let later = BrainEncounter(id: "2026-11-02#0", date: "2026-11-02", title: "Call")
        client.pageResult = .success(personPage([later, new, old]))
        await viewModel.load()
        XCTAssertEqual(viewModel.person?.layout.timeline.count, 3)
        XCTAssertEqual(viewModel.person?.landed, ["2026-10-31#0": 1])
    }

    func testANoteLandsWithTheFirstPageThatHasItWhenTheReloadFailed() async throws {
        let client = FakeBrainClient()
        let old = BrainEncounter(id: "2026-10-01#0", date: "2026-10-01", title: "Dinner")
        client.pageResult = .success(personPage([old]))
        let viewModel = BrainPageViewModel(module: .people, id: "crm/contacts/Dara.md", client: client,
                                           cache: try makeCache(), onAPIError: { _ in })
        await viewModel.load()
        client.pageResult = .failure(URLError(.notConnectedToInternet))
        _ = try await viewModel.logCatchUp("Coffee", kind: .note)
        await viewModel.settled()
        XCTAssertEqual(viewModel.landedWrites, 1, "the server took the note")
        XCTAssertEqual(viewModel.person?.landed, [:], "but the page that shows it didn't come back")

        let new = BrainEncounter(id: "2026-10-31#0", date: "2026-10-31", bullets: ["Coffee"])
        client.pageResult = .success(personPage([new, old]))
        await viewModel.load()
        XCTAssertEqual(viewModel.person?.landed, ["2026-10-31#0": 1])
    }

    func testAReloadThatBringsNothingLandsNothingLater() async throws {
        let client = FakeBrainClient()
        let old = BrainEncounter(id: "2026-10-01#0", date: "2026-10-01", title: "Dinner")
        client.pageResult = .success(personPage([old]))
        let viewModel = BrainPageViewModel(module: .people, id: "crm/contacts/Dara.md", client: client,
                                           cache: try makeCache(), onAPIError: { _ in })
        await viewModel.load()
        // The server took the note, but the page it sends back is the one already shown.
        _ = try await viewModel.logCatchUp("Coffee", kind: .note)
        await viewModel.settled()
        XCTAssertEqual(viewModel.person?.landed, [:])

        // A refresh much later brings someone else's change: it is not this catch-up landing.
        let later = BrainEncounter(id: "2026-11-02#0", date: "2026-11-02", title: "Call")
        client.pageResult = .success(personPage([later, old]))
        await viewModel.load()
        XCTAssertEqual(viewModel.person?.layout.timeline.count, 2)
        XCTAssertEqual(viewModel.person?.landed, [:])
    }

    func testANoteTheVaultHeldLandsNothing() async throws {
        let client = FakeBrainClient()
        let old = BrainEncounter(id: "2026-10-01#0", date: "2026-10-01", title: "Dinner")
        client.pageResult = .success(personPage([old]))
        let viewModel = BrainPageViewModel(module: .people, id: "crm/contacts/Dara.md", client: client,
                                           cache: try makeCache(), onAPIError: { _ in })
        await viewModel.load()
        client.logResult = .success(BrainPersonLogResult(held: true))
        // The page moved for another reason while the held note waits.
        client.pageResult = .success(personPage([BrainEncounter(id: "2026-10-20#0", date: "2026-10-20", title: "Lunch"), old]))
        _ = try await viewModel.logCatchUp("Saw them", kind: .note)
        await viewModel.settled()
        XCTAssertEqual(viewModel.person?.layout.timeline.count, 2)
        XCTAssertEqual(viewModel.person?.landed, [:], "the held note isn't on the page, so no row claims to be it")
    }

    func testAJournalDaysNeighbourLoadsWithoutAHub() async throws {
        let client = FakeBrainClient()
        client.pageResult = .success(samplePage)
        let viewModel = BrainPageViewModel(module: .journal, id: "journal/2026-10-06.md", client: client,
                                           cache: try makeCache(), onAPIError: { _ in })
        let next = await viewModel.loadedSibling(module: .journal, id: "journal/2026-10-07.md", hub: nil)
        XCTAssertEqual(next?.page, samplePage)
        XCTAssertEqual(client.pageCalls.map(\.hub), [nil])
    }

    func testSearchResultsHoldStillWhileTheNextSearchRuns() async {
        typealias Results = BrainSearchResults
        func content(_ viewModel: BrainSearchViewModel) -> Results.Content {
            Results.content(query: viewModel.query, result: viewModel.result, isSearching: viewModel.isSearching,
                            didFail: viewModel.didFail)
        }
        let client = FakeBrainClient()
        let wiki = BrainSearchGroup(module: .wiki, total: 1, items: [BrainRef(module: .wiki, id: "a")])
        let people = BrainSearchGroup(module: .people, total: 1, items: [BrainRef(module: .people, id: "p")])
        let first = BrainSearchResult(groups: [BrainSearchGroup(module: .journal), wiki, people])
        let second = BrainSearchResult(groups: [BrainSearchGroup(module: .wiki, total: 1, items: [BrainRef(module: .wiki, id: "b")])])
        client.searchResults = ["ma": first, "mar": second]
        let viewModel = BrainSearchViewModel(client: client, debounce: .zero)

        let gate = Gate()
        client.searchGate = gate
        viewModel.query = "ma"
        await gate.waitEntered()
        XCTAssertEqual(content(viewModel), .searching, "the first search has no rows to keep, so it shows the spinner row")
        gate.open()
        await viewModel.settled()
        XCTAssertEqual(content(viewModel), .groups([wiki, people], searchingIn: nil), "empty groups drop out")

        let next = Gate()
        client.searchGate = next
        viewModel.query = "mar"
        await next.waitEntered()
        // The rows on screen stay, with no spinner row above them: the mark rides the first header.
        XCTAssertEqual(content(viewModel), .groups([wiki, people], searchingIn: .wiki))
        next.open()
        await viewModel.settled()
        XCTAssertEqual(content(viewModel), .groups(second.groups, searchingIn: nil))
    }

    func testSearchContentForTheStatesWithoutResults() {
        typealias Results = BrainSearchResults
        let none = BrainSearchResult(groups: [BrainSearchGroup(module: .wiki)])
        XCTAssertEqual(Results.content(query: "m", result: none, isSearching: true, didFail: false), .none, "too short to search")
        XCTAssertEqual(Results.content(query: "ma", result: none, isSearching: false, didFail: true), .failed)
        XCTAssertEqual(Results.content(query: "ma", result: none, isSearching: false, didFail: false), .noMatches)
        XCTAssertEqual(Results.content(query: "ma", result: none, isSearching: true, didFail: false), .searching,
                       "no matches yet is not 'no matches' while the next search runs")
        XCTAssertEqual(Results.content(query: "ma", result: nil, isSearching: false, didFail: false), .none)
    }

    func testAPersonPageIsLaidOutOnceWhenItLoads() async throws {
        let client = FakeBrainClient()
        let person = BrainPerson(encounters: [BrainEncounter(id: "2026-10-01#1", date: "2026-10-01", title: "Dinner",
                                                             bullets: ["Talked about **Lisbon**"], body: "")],
                                 catchup: "Moving to Lisbon.")
        client.pageResult = .success(BrainPage(item: BrainItem(module: .people, id: "crm/contacts/Dara.md", title: "Dara"),
                                               person: person))
        let viewModel = BrainPageViewModel(module: .people, id: "crm/contacts/Dara.md", client: client,
                                           cache: try makeCache(), onAPIError: { _ in })
        await viewModel.load()
        let built = try XCTUnwrap(viewModel.person)
        XCTAssertEqual(built.layout.timeline.map(\.id), ["2026-10-01#1"])
        XCTAssertEqual(built.layout.catchUp?.summary, "Moving to Lisbon.")

        client.pageResult = .success(samplePage)
        let wiki = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: try makeCache(), onAPIError: { _ in })
        await wiki.load()
        XCTAssertNil(wiki.person)
    }

    func testLoadedSiblingIsNilWhenTheNextPageFails() async throws {
        let client = FakeBrainClient()
        client.pageResult = .success(samplePage)
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: try makeCache(), onAPIError: { _ in })
        await viewModel.load()
        client.pageResult = .failure(URLError(.notConnectedToInternet))
        let next = await viewModel.loadedSibling(module: .wiki, id: "p2", hub: "hub")
        XCTAssertNil(next)
        XCTAssertEqual(viewModel.page, samplePage)
    }

    func testLoadedSiblingFallsBackToItsSavedCopy() async throws {
        let cache = try makeCache()
        let saved = BrainPage(item: BrainItem(module: .wiki, id: "p2", title: "Page Two"), content: "Saved")
        try BrainCache.store(saved, server: cache.server, kind: "page", id: "p2", in: try XCTUnwrap(cache.context))
        let client = FakeBrainClient()
        client.pageResult = .failure(URLError(.notConnectedToInternet))
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: cache, onAPIError: { _ in })
        let next = await viewModel.loadedSibling(module: .wiki, id: "p2", hub: "hub")
        XCTAssertEqual(next?.page, saved)
        XCTAssertEqual(next?.hub, "hub")
    }

    func testPage404SetsMissing() async {
        let client = FakeBrainClient()
        client.pageResult = .failure(APIError.http(statusCode: 404, body: nil))
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        XCTAssertTrue(viewModel.isMissing)
        XCTAssertEqual(viewModel.state, .failed("This page moved or was removed"))
    }

    func testModules404IsUnavailable() async {
        let client = FakeBrainClient()
        client.modulesResult = .failure(APIError.http(statusCode: 404, body: nil))
        let viewModel = BrainHomeViewModel(client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        XCTAssertEqual(viewModel.state, .unavailable)
    }

    /// Home refreshes on every appear; a reload over shown modules must never flash a spinner.
    func testHomeReloadWithModulesNeverPassesThroughLoading() async {
        let client = FakeBrainClient()
        let first = [BrainModule(id: .wiki, title: "Wiki", count: 1)]
        let second = [BrainModule(id: .wiki, title: "Wiki", count: 2)]
        client.modulesResult = .success(first)
        let viewModel = BrainHomeViewModel(client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        XCTAssertEqual(viewModel.state, .loaded(first))

        let gate = Gate()
        client.modulesGate = gate
        client.modulesResult = .success(second)
        let reload = Task { await viewModel.load() }
        await gate.waitEntered()
        XCTAssertEqual(viewModel.state, .loaded(first))
        XCTAssertEqual(viewModel.modules, first)
        gate.open()
        await reload.value
        XCTAssertEqual(viewModel.state, .loaded(second))
    }

    func testSearchResumeRerunsTheCurrentQueryAfterCancel() async {
        let client = FakeBrainClient()
        let viewModel = BrainSearchViewModel(client: client, debounce: .zero)
        viewModel.query = "marcus"
        viewModel.cancel()
        XCTAssertFalse(viewModel.isSearching)
        viewModel.resume()
        XCTAssertTrue(viewModel.isSearching)
        await viewModel.settled()
        XCTAssertEqual(client.searchQueries, ["marcus"])
        XCTAssertNotNil(viewModel.result)

        viewModel.query = "m"
        viewModel.resume()
        XCTAssertFalse(viewModel.isSearching)
    }

    func testTagSelectionReloadsWithTag() async {
        let client = FakeBrainClient()
        let viewModel = BrainListViewModel(module: .wiki, client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        viewModel.selectedTag = "swift"
        await viewModel.settled()
        XCTAssertEqual(client.listCalls.map(\.tag), [nil, "swift"])
        XCTAssertEqual(client.listCalls.map(\.cursor), [nil, nil])
    }

    func testAListOpenedOnATagLoadsFilteredWithoutAnUnfilteredLoadFirst() async throws {
        let client = FakeBrainClient()
        let viewModel = BrainListViewModel(module: .wiki, tag: "habits", client: client, cache: try makeCache())
        XCTAssertEqual(viewModel.selectedTag, "habits")
        await viewModel.load()
        XCTAssertEqual(client.listCalls.map(\.tag), ["habits"])
    }

    func testLoadMoreAppendsUsingCursorAndStopsWhenNil() async {
        let client = FakeBrainClient()
        client.listResults = [
            .success(BrainList(items: [BrainItem(module: .wiki, id: "a")], nextCursor: 20)),
            .success(BrainList(items: [BrainItem(module: .wiki, id: "b")], nextCursor: nil)),
        ]
        let viewModel = BrainListViewModel(module: .wiki, client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        await viewModel.loadMore()
        await viewModel.loadMore()
        XCTAssertEqual(viewModel.list?.items.map(\.id), ["a", "b"])
        XCTAssertEqual(client.listCalls.map(\.cursor), [nil, 20])
    }

    func testLoadMoreFailureIsFlaggedAndClearedByRetryOrReload() async {
        let client = FakeBrainClient()
        let first = BrainList(items: [BrainItem(module: .highlights, id: "a")], nextCursor: 20)
        client.listResults = [
            .success(first),
            .failure(URLError(.timedOut)),
            .success(BrainList(items: [BrainItem(module: .highlights, id: "b")], nextCursor: 40)),
            .failure(URLError(.timedOut)),
            .success(first),
        ]
        let viewModel = BrainListViewModel(module: .highlights, client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        XCTAssertFalse(viewModel.loadMoreFailed)

        await viewModel.loadMore()
        XCTAssertTrue(viewModel.loadMoreFailed, "a failing page is flagged")
        XCTAssertFalse(viewModel.isLoadingMore)

        await viewModel.loadMore()
        XCTAssertFalse(viewModel.loadMoreFailed, "a later success clears it")
        XCTAssertEqual(viewModel.list?.items.map(\.id), ["a", "b"])

        await viewModel.loadMore()
        XCTAssertTrue(viewModel.loadMoreFailed)
        await viewModel.load()
        XCTAssertFalse(viewModel.loadMoreFailed, "a reload clears it")
        XCTAssertEqual(client.listCalls.map(\.cursor), [nil, 20, 20, 40, nil])
    }

    func testPage404WithCachedCopyStillShowsIt() async throws {
        let cache = try makeCache()
        try BrainCache.store(samplePage, server: cache.server, kind: "page", id: "p1", in: try XCTUnwrap(cache.context))
        let client = FakeBrainClient()
        client.pageResult = .failure(APIError.http(statusCode: 404, body: nil))
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: cache, onAPIError: { _ in })
        await viewModel.load()
        XCTAssertTrue(viewModel.isMissing)
        XCTAssertEqual(viewModel.state, .loaded(samplePage))
        XCTAssertTrue(viewModel.isShowingCachedCopy)
    }

    func testLoadMoreDuringTagChangeCannotOverwriteTheNewList() async {
        let client = FakeBrainClient()
        client.listResults = [
            .success(BrainList(items: [BrainItem(module: .wiki, id: "a")], nextCursor: 20)),
            .success(BrainList(items: [BrainItem(module: .wiki, id: "x1")], nextCursor: nil)),
            .success(BrainList(items: [BrainItem(module: .wiki, id: "stale")], nextCursor: nil)),
        ]
        let viewModel = BrainListViewModel(module: .wiki, client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        viewModel.selectedTag = "x"
        await viewModel.loadMore()
        await viewModel.settled()
        XCTAssertEqual(viewModel.list?.items.map(\.id), ["x1"])
        XCTAssertEqual(client.listCalls.map(\.cursor), [nil, nil])
    }

    func testCancelledLoadMoreDoesNotWedgeLaterLoadMore() async {
        let client = FakeBrainClient()
        client.listResults = [
            .success(BrainList(items: [BrainItem(module: .wiki, id: "a")], nextCursor: 20)),
            .success(BrainList(items: [BrainItem(module: .wiki, id: "b")], nextCursor: nil)),
            .success(BrainList(items: [BrainItem(module: .wiki, id: "c")], nextCursor: nil)),
        ]
        let viewModel = BrainListViewModel(module: .wiki, client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        let gate = Gate()
        client.pagedListGate = gate
        let task = Task { await viewModel.loadMore() }
        await gate.waitEntered()
        task.cancel()
        gate.open()
        await task.value
        client.pagedListGate = nil
        await viewModel.loadMore()
        XCTAssertEqual(client.listCalls.map(\.cursor), [nil, 20, 20])
        XCTAssertEqual(viewModel.list?.items.map(\.id), ["a", "c"])
    }

    func testLoadMoreAlreadyInFlightWhenTagChangesCannotOverwrite() async {
        let client = FakeBrainClient()
        client.listResults = [
            .success(BrainList(items: [BrainItem(module: .wiki, id: "a")], nextCursor: 20)),
            .success(BrainList(items: [BrainItem(module: .wiki, id: "stale")], nextCursor: nil)),
            .success(BrainList(items: [BrainItem(module: .wiki, id: "x1")], nextCursor: nil)),
        ]
        let viewModel = BrainListViewModel(module: .wiki, client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        let gate = Gate()
        client.pagedListGate = gate
        let task = Task { await viewModel.loadMore() }
        await gate.waitEntered()
        viewModel.selectedTag = "x"
        await viewModel.settled()
        gate.open()
        await task.value
        XCTAssertEqual(viewModel.list?.items.map(\.id), ["x1"])
    }

    func testCancelledFirstLoadDoesNotWedgeLoading() async {
        let client = FakeBrainClient()
        client.listResults = [
            .success(BrainList(items: [BrainItem(module: .wiki, id: "a")], nextCursor: 20)),
            .success(BrainList(items: [BrainItem(module: .wiki, id: "a")], nextCursor: 20)),
            .success(BrainList(items: [BrainItem(module: .wiki, id: "b")], nextCursor: nil)),
        ]
        let viewModel = BrainListViewModel(module: .wiki, client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        let gate = Gate()
        client.firstListGate = gate
        let task = Task { await viewModel.load() }
        await gate.waitEntered()
        task.cancel()
        gate.open()
        await task.value
        XCTAssertFalse(viewModel.isLoading)
        client.firstListGate = nil
        await viewModel.load()
        await viewModel.loadMore()
        XCTAssertEqual(viewModel.list?.items.map(\.id), ["a", "b"])
    }

    func testSearchFailureClearsResultAndFlagsFailure() async {
        let client = FakeBrainClient()
        client.failingSearches = ["mark"]
        var reported = 0
        let viewModel = BrainSearchViewModel(client: client, debounce: .zero, onAPIError: { _ in reported += 1 })
        viewModel.query = "marc"
        await viewModel.settled()
        XCTAssertNotNil(viewModel.result)
        XCTAssertFalse(viewModel.didFail)
        viewModel.query = "mark"
        await viewModel.settled()
        XCTAssertNil(viewModel.result)
        XCTAssertTrue(viewModel.didFail)
        XCTAssertEqual(reported, 1)
        viewModel.query = "mar"
        XCTAssertFalse(viewModel.didFail)
    }

    func testPagePassesItsHubToTheServer() async {
        let client = FakeBrainClient()
        client.pageResult = .success(samplePage)
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", hub: "wiki/hub.md", client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        XCTAssertEqual(client.pageCalls.map(\.hub), ["wiki/hub.md"])
    }

    func testSiblingLoadsTheNextPageInTheSameHub() async {
        let client = FakeBrainClient()
        client.pageResult = .success(samplePage)
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        let next = viewModel.sibling(module: .people, id: "p2", hub: "wiki/hub.md")
        XCTAssertEqual(next.state, .loading)
        await next.load()
        XCTAssertEqual(client.pageCalls.map(\.id), ["p1", "p2"])
        XCTAssertEqual(client.pageCalls.map(\.hub), [nil, "wiki/hub.md"])
        XCTAssertEqual(next.module, .people)
        XCTAssertEqual(next.state, .loaded(samplePage))
    }
}

extension BrainViewModelTests {
    private var sampleHome: BrainHome {
        BrainHome(
            bites: [BrainBite(id: "b1", kind: .idea, text: "An idea", ref: BrainRef(module: .wiki, id: "wiki/a.md", title: "A"),
                              byline: "Wiki", index: 1, count: 3)],
            batch: 0,
            hasMore: true
        )
    }

    func testHomeLoadsTheDeckWithTheModules() async {
        let client = FakeBrainClient()
        client.modulesResult = .success([BrainModule(id: .wiki, title: "Wiki", count: 2)])
        client.homeResult = .success(sampleHome)
        let viewModel = BrainHomeViewModel(client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        XCTAssertEqual(viewModel.home, sampleHome)
    }

    func testHomeWithoutTheHomeRouteStillShowsTheModules() async {
        let client = FakeBrainClient()
        let modules = [BrainModule(id: .wiki, title: "Wiki", count: 2)]
        client.modulesResult = .success(modules)
        client.homeResult = .failure(URLError(.badServerResponse))
        var reported = 0
        let viewModel = BrainHomeViewModel(client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in reported += 1 })
        await viewModel.load()
        XCTAssertEqual(viewModel.state, .loaded(modules))
        XCTAssertTrue(viewModel.home.isEmpty)
        XCTAssertEqual(reported, 0, "the home route is best effort and never reports an error")
    }

    func testFailedHomeRefreshKeepsWhatWasShown() async {
        let client = FakeBrainClient()
        client.modulesResult = .success([BrainModule(id: .wiki, title: "Wiki", count: 2)])
        client.homeResult = .success(sampleHome)
        let viewModel = BrainHomeViewModel(client: client, cache: BrainCacheHandle(server: URL(string: "https://a.example")!, context: nil), onAPIError: { _ in })
        await viewModel.load()
        client.homeResult = .failure(URLError(.timedOut))
        await viewModel.load()
        XCTAssertEqual(viewModel.home, sampleHome)
    }

    // MARK: Review position

    private var reviewServer: URL { URL(string: "https://a.example")! }

    private func makeReviewStore() -> BrainReviewStore {
        BrainReviewStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    }

    private func bites(_ count: Int) -> [BrainBite] {
        (0..<count).map { BrainBite(id: "b\($0)", kind: .idea, text: "Idea \($0)", ref: BrainRef(module: .wiki, id: "wiki/\($0).md", title: "T\($0)")) }
    }

    private func makeReviewModel(client: FakeBrainClient, store: BrainReviewStore, today: String = "2026-10-14") -> BrainHomeViewModel {
        BrainHomeViewModel(client: client, cache: BrainCacheHandle(server: reviewServer, context: nil), onAPIError: { _ in },
                           reviewStore: store, today: { today })
    }

    func testReviewRestoresTodaysPosition() async {
        let store = makeReviewStore()
        store.save(BrainReviewPosition(day: "2026-10-14", batch: 1, index: 4), for: reviewServer)
        let client = FakeBrainClient()
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 1, hasMore: true))
        let viewModel = makeReviewModel(client: client, store: store)
        await viewModel.load()
        XCTAssertEqual(client.requestedBatches, [1])
        XCTAssertEqual(viewModel.reviewIndex, 4)
    }

    func testReviewResetsOnANewDay() async {
        let store = makeReviewStore()
        store.save(BrainReviewPosition(day: "2026-10-13", batch: 1, index: 4), for: reviewServer)
        let client = FakeBrainClient()
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 0, hasMore: true))
        let viewModel = makeReviewModel(client: client, store: store)
        await viewModel.load()
        XCTAssertEqual(client.requestedBatches, [0])
        XCTAssertEqual(viewModel.reviewIndex, 0)
    }

    func testReviewIndexClampsToAShorterBatch() async {
        let store = makeReviewStore()
        store.save(BrainReviewPosition(day: "2026-10-14", batch: 0, index: 9), for: reviewServer)
        let client = FakeBrainClient()
        client.homeResult = .success(BrainHome(bites: bites(3), batch: 0, hasMore: false))
        let viewModel = makeReviewModel(client: client, store: store)
        await viewModel.load()
        XCTAssertEqual(viewModel.reviewPages.count, 4)
        XCTAssertEqual(viewModel.reviewPages.last, .summary)
        XCTAssertEqual(viewModel.reviewIndex, 3)
    }

    func testReviewPagesAreEmptyWithoutBites() async {
        let viewModel = makeReviewModel(client: FakeBrainClient(), store: makeReviewStore())
        await viewModel.load()
        XCTAssertTrue(viewModel.reviewPages.isEmpty)
        XCTAssertEqual(viewModel.reviewIndex, 0)
    }

    func testReviewIndexPersistsWhenSet() async {
        let store = makeReviewStore()
        let client = FakeBrainClient()
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 0, hasMore: true))
        let viewModel = makeReviewModel(client: client, store: store)
        await viewModel.load()
        viewModel.reviewIndex = 6
        XCTAssertEqual(store.position(for: reviewServer), BrainReviewPosition(day: "2026-10-14", batch: 0, index: 6))
    }

    func testDealMoreLoadsTheNextBatch() async {
        let store = makeReviewStore()
        let client = FakeBrainClient()
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 0, hasMore: true))
        let viewModel = makeReviewModel(client: client, store: store)
        await viewModel.load()
        viewModel.reviewIndex = 10
        await viewModel.dealMore()
        XCTAssertEqual(client.requestedBatches.last, 1)
        XCTAssertEqual(viewModel.reviewIndex, 0)
        XCTAssertEqual(store.position(for: reviewServer), BrainReviewPosition(day: "2026-10-14", batch: 1, index: 0))
    }

    func testFailedDealMoreKeepsTheCurrentBatch() async {
        let store = makeReviewStore()
        let client = FakeBrainClient()
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 0, hasMore: true))
        let viewModel = makeReviewModel(client: client, store: store)
        await viewModel.load()
        viewModel.reviewIndex = 10
        client.homeResult = .failure(URLError(.timedOut))
        await viewModel.dealMore()
        XCTAssertEqual(viewModel.reviewIndex, 10)
        XCTAssertEqual(viewModel.home.batch, 0)
        XCTAssertEqual(store.position(for: reviewServer), BrainReviewPosition(day: "2026-10-14", batch: 0, index: 10))
    }

    func testTheDeckShowsEvenWhenTheModuleListFails() async {
        let client = FakeBrainClient()
        client.modulesResult = .failure(URLError(.timedOut))
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 0, hasMore: true))
        let viewModel = makeReviewModel(client: client, store: makeReviewStore())
        await viewModel.load()
        XCTAssertEqual(viewModel.home.bites.count, 10)
        XCTAssertFalse(viewModel.deckFailed)
    }

    func testAFailedDeckWithNothingShownIsAFailureNotAnEmptyDay() async {
        let client = FakeBrainClient()
        client.modulesResult = .success([BrainModule(id: .wiki, title: "Wiki", count: 2)])
        client.homeResult = .failure(URLError(.notConnectedToInternet))
        let viewModel = makeReviewModel(client: client, store: makeReviewStore())
        await viewModel.load()
        XCTAssertTrue(viewModel.deckFailed)

        client.homeResult = .failure(APIError.http(statusCode: 404, body: nil))
        await viewModel.load()
        XCTAssertFalse(viewModel.deckFailed, "a server without the home route has nothing to review, not a failure")
    }

    func testAFailedTenMoreSaysSoAndReports() async {
        let client = FakeBrainClient()
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 0, hasMore: true))
        var reported = 0
        let viewModel = BrainHomeViewModel(client: client, cache: BrainCacheHandle(server: reviewServer, context: nil),
                                           onAPIError: { _ in reported += 1 }, reviewStore: makeReviewStore(), today: { "2026-10-14" })
        await viewModel.load()
        client.homeResult = .failure(URLError(.timedOut))
        await viewModel.dealMore()
        XCTAssertTrue(viewModel.dealMoreFailed)
        XCTAssertEqual(reported, 1)
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 1, hasMore: false))
        await viewModel.dealMore()
        XCTAssertFalse(viewModel.dealMoreFailed)
    }

    func testAFreshHomeSkipsTheNetworkButPicksUpTheReviewPosition() async {
        let store = makeReviewStore()
        let client = FakeBrainClient()
        client.modulesResult = .success([BrainModule(id: .wiki, title: "Wiki", count: 2)])
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 0, hasMore: true))
        let viewModel = makeReviewModel(client: client, store: store)
        let start = Date()
        await viewModel.refreshIfStale(now: start)
        XCTAssertEqual(client.requestedBatches.count, 1)
        store.save(BrainReviewPosition(day: "2026-10-14", batch: 0, index: 6), for: reviewServer)  // swiped on Review
        await viewModel.refreshIfStale(now: start.addingTimeInterval(60))
        XCTAssertEqual(client.requestedBatches.count, 1, "fresh: no refetch")
        XCTAssertEqual(viewModel.reviewIndex, 6)
        await viewModel.refreshIfStale(now: start.addingTimeInterval(600))
        XCTAssertEqual(client.requestedBatches.count, 2, "stale: refetch")
    }

    func testBiteTextsAreParsedWithTheDeck() async {
        let client = FakeBrainClient()
        let untitled = BrainBite(id: "u", kind: .quote, text: "Be **kind**", ref: BrainRef(module: .highlights, id: "h"))
        client.homeResult = .success(BrainHome(bites: bites(3) + [untitled], batch: 0, hasMore: false))
        let viewModel = makeReviewModel(client: client, store: makeReviewStore())
        await viewModel.load()
        XCTAssertEqual(Set(viewModel.biteTexts.keys), ["b0", "b1", "b2", "u"])
        XCTAssertEqual(viewModel.biteTexts["b1"].map { String($0.lead.characters) }, "Idea 1")
        // The summary card's rows read these on every drag frame, so they are built here, once.
        XCTAssertEqual(viewModel.biteTexts["b1"]?.summaryTitle, "T1")
        XCTAssertEqual(viewModel.biteTexts["u"]?.summaryTitle, "Be kind", "no source title: its own words, marks dropped")
    }

    func testTheReviewIsLoadingUntilItsDeckHasAnswered() async {
        let client = FakeBrainClient()
        client.modulesResult = .success([BrainModule(id: .wiki, title: "Wiki", count: 2)])
        client.homeResult = .success(BrainHome())
        let viewModel = makeReviewModel(client: client, store: makeReviewStore())
        XCTAssertFalse(viewModel.deckSettled)
        await viewModel.load()
        XCTAssertTrue(viewModel.deckSettled, "an empty deck that answered is an empty day")

        let failing = FakeBrainClient()
        failing.homeResult = .failure(URLError(.notConnectedToInternet))
        let failed = makeReviewModel(client: failing, store: makeReviewStore())
        await failed.load()
        XCTAssertTrue(failed.deckSettled)
        XCTAssertTrue(failed.deckFailed)
    }

    func testTheReviewScreensPhases() {
        typealias Review = BrainReviewView
        XCTAssertEqual(Review.phase(hasPages: false, deckSettled: false, modulesFailed: false, deckFailed: false), .loading)
        XCTAssertEqual(Review.phase(hasPages: false, deckSettled: false, modulesFailed: true, deckFailed: false), .loading,
                       "the deck stands on its own: a failed module list doesn't fail it early")
        XCTAssertEqual(Review.phase(hasPages: true, deckSettled: false, modulesFailed: true, deckFailed: false), .deck,
                       "a saved deck shows while the fetch runs")
        XCTAssertEqual(Review.phase(hasPages: false, deckSettled: true, modulesFailed: false, deckFailed: false), .empty)
        XCTAssertEqual(Review.phase(hasPages: false, deckSettled: true, modulesFailed: false, deckFailed: true), .failed)
        XCTAssertEqual(Review.phase(hasPages: false, deckSettled: true, modulesFailed: true, deckFailed: false), .failed)
    }

    func testTheReviewOpensOnItsSavedDeck() async throws {
        let cache = try makeCache(server: reviewServer)
        let client = FakeBrainClient()
        client.homeResult = .success(BrainHome(bites: bites(4), batch: 0, hasMore: false))
        let store = makeReviewStore()
        let first = BrainHomeViewModel(client: client, cache: cache, onAPIError: { _ in }, reviewStore: store,
                                       today: { "2026-10-14" })
        await first.load()
        first.reviewIndex = 2

        let reopened = BrainHomeViewModel(client: client, cache: cache, onAPIError: { _ in }, reviewStore: store,
                                          today: { "2026-10-14" })
        reopened.showSavedDeck()
        XCTAssertEqual(reopened.reviewPages.count, 5, "four bites and the summary, before any fetch")
        XCTAssertEqual(reopened.reviewIndex, 2)
        XCTAssertEqual(client.requestedBatches.count, 1, "showing the saved deck asks the server nothing")
        XCTAssertFalse(reopened.deckSettled)
    }

    func testReviewDots() {
        XCTAssertEqual((0..<3).map { BrainHomeLayout.reviewDot($0, at: 0) }, ["missed", "missed", "missed"])
        XCTAssertEqual((0..<3).map { BrainHomeLayout.reviewDot($0, at: 1) }, ["done", "today", "missed"])
        XCTAssertEqual((0..<3).map { BrainHomeLayout.reviewDot($0, at: 3) }, ["done", "done", "done"])
    }

    func testAFailedListRefreshKeepsThePagesShown() async {
        let client = FakeBrainClient()
        let first = BrainList(items: [BrainItem(module: .articles, id: "a1", date: "")], nextCursor: 1)
        let second = BrainList(items: [BrainItem(module: .articles, id: "a2", date: "")], nextCursor: nil)
        client.listResults = [.success(first), .success(second), .failure(URLError(.timedOut))]
        let viewModel = BrainListViewModel(module: .articles, client: client,
                                           cache: BrainCacheHandle(server: reviewServer, context: nil))
        await viewModel.load()
        await viewModel.loadMore()
        let loads = viewModel.loads
        await viewModel.load()
        XCTAssertEqual(viewModel.list?.items.map(\.id), ["a1", "a2"])
        XCTAssertFalse(viewModel.isShowingCachedCopy)
        XCTAssertEqual(viewModel.loads, loads + 1, "the journal's paging restarts after any reload")
    }

    /// The calendar's days grow with each older page instead of being rebuilt from every item, and a reload
    /// starts them over from its first page.
    func testTheJournalIndexGrowsPageByPage() async {
        let client = FakeBrainClient()
        func day(_ date: String) -> BrainItem { BrainItem(module: .journal, id: "journal/\(date).md", date: date) }
        let first = BrainList(items: [day("2026-10-12"), day("2026-10-06")], nextCursor: 1)
        let second = BrainList(items: [day("2026-10-06"), day("2026-08-03")], nextCursor: nil)
        client.listResults = [.success(first), .success(second), .success(first)]
        let viewModel = BrainListViewModel(module: .journal, client: client,
                                           cache: BrainCacheHandle(server: reviewServer, context: nil))
        await viewModel.load()
        XCTAssertEqual(viewModel.journal.monthCounts, ["2026-10": 2])
        await viewModel.loadMore()
        XCTAssertEqual(viewModel.journal.monthCounts, ["2026-10": 2, "2026-08": 1], "a repeated day counts once")
        XCTAssertEqual(viewModel.journal.oldest, "2026-08-03")
        XCTAssertEqual(viewModel.journal.newest, "2026-10-12")
        XCTAssertEqual(BrainJournalCalendarLayout.months(oldest: viewModel.journal.oldest, newest: viewModel.journal.newest,
                                                         today: BrainJournalCalendarLayout.date(fromKey: "2026-10-20")!,
                                                         local: Calendar(identifier: .gregorian)).map(\.id),
                       ["2026-10", "2026-09", "2026-08"])
        await viewModel.load()
        XCTAssertEqual(viewModel.journal.monthCounts, ["2026-10": 2])
    }

    /// People rows are searched or filtered once per list, search and relationship, not on every render.
    func testPeopleRowsAreKeptUntilTheListOrSearchMoves() async {
        let client = FakeBrainClient()
        let people = BrainList(items: [BrainItem(module: .people, id: "p/ada.md", title: "Ada Lovelace", relationshipType: "friend"),
                                       BrainItem(module: .people, id: "p/bo.md", title: "Bo Test", relationshipType: "family"),
                                       BrainItem(module: .people, id: "p/ada.md", title: "Ada Lovelace", relationshipType: "friend")],
                               nextCursor: nil)
        client.listResults = [.success(people)]
        let viewModel = BrainListViewModel(module: .people, client: client,
                                           cache: BrainCacheHandle(server: reviewServer, context: nil))
        await viewModel.load()
        XCTAssertEqual(viewModel.everyone.map(\.id), ["p/ada.md", "p/bo.md"])
        XCTAssertEqual(Set(viewModel.peopleRelationships.map(\.type)), ["friend", "family"])
        let memo = BrainPeopleRowsMemo()
        XCTAssertEqual(memo.rows(for: viewModel, query: "", relationship: "family").map(\.id), ["p/bo.md"])
        XCTAssertEqual(memo.rows(for: viewModel, query: "ada", relationship: "family").map(\.id), ["p/ada.md"],
                       "a search covers everyone")
        XCTAssertEqual(memo.rows(for: viewModel, query: "", relationship: nil).count, 2)
    }

    func testADeckLeftOpenOvernightKeepsItsOwnDay() async {
        let store = makeReviewStore()
        let client = FakeBrainClient()
        client.homeResult = .success(BrainHome(bites: bites(10), batch: 0, hasMore: true))
        var day = "2026-10-14"
        let viewModel = BrainHomeViewModel(
            client: client, cache: BrainCacheHandle(server: reviewServer, context: nil), onAPIError: { _ in },
            reviewStore: store, today: { day })
        XCTAssertFalse(viewModel.needsNewDay, "nothing on screen yet")
        await viewModel.load()
        await viewModel.dealMore()
        XCTAssertEqual(viewModel.deckDay, "2026-10-14")
        XCTAssertFalse(viewModel.needsNewDay)

        day = "2026-10-15"
        XCTAssertTrue(viewModel.needsNewDay)
        viewModel.reviewIndex = 3
        XCTAssertEqual(store.position(for: reviewServer), BrainReviewPosition(day: "2026-10-14", batch: 1, index: 3),
                       "a swipe on yesterday's deck is saved as yesterday's")

        await viewModel.load()
        XCTAssertEqual(client.requestedBatches.last, 0, "the new day starts at batch 0")
        XCTAssertEqual(viewModel.reviewIndex, 0)
        XCTAssertEqual(viewModel.deckDay, "2026-10-15")
        XCTAssertFalse(viewModel.needsNewDay)
    }

    // MARK: Saved copy first

    /// A page opens on its saved copy (no offline note) while the fetch runs; the live page replaces it.
    func testAPageShowsItsSavedCopyUntilTheLivePageLands() async throws {
        let cache = try makeCache()
        try BrainCache.store(samplePage, server: cache.server, kind: "page", id: "p1", in: try XCTUnwrap(cache.context))
        let live = BrainPage(item: BrainItem(module: .wiki, id: "p1", title: "Page One"), content: "Newer body")
        let client = FakeBrainClient()
        client.pageResult = .success(live)
        let gate = Gate()
        client.pageGate = gate
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: cache, onAPIError: { _ in })
        let load = Task { await viewModel.load() }
        await gate.waitEntered()
        XCTAssertEqual(viewModel.state, .loaded(samplePage))
        XCTAssertFalse(viewModel.isShowingCachedCopy, "not offline: the fetch hasn't failed")
        XCTAssertFalse(viewModel.hasFetched)
        gate.open()
        await load.value
        XCTAssertEqual(viewModel.page, live)
        XCTAssertFalse(viewModel.isShowingCachedCopy)
        XCTAssertTrue(viewModel.hasFetched)
    }

    /// "Offline, showing saved copy" appears only once the fetch behind the saved copy fails.
    func testAPagesOfflineNoteWaitsForTheFailedFetch() async throws {
        let cache = try makeCache()
        try BrainCache.store(samplePage, server: cache.server, kind: "page", id: "p1", in: try XCTUnwrap(cache.context))
        let client = FakeBrainClient()
        client.pageResult = .failure(URLError(.notConnectedToInternet))
        let gate = Gate()
        client.pageGate = gate
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: cache, onAPIError: { _ in })
        viewModel.showSavedCopy()
        XCTAssertEqual(viewModel.page, samplePage, "shown before the load starts, for the zoom's first frame")
        let load = Task { await viewModel.load() }
        await gate.waitEntered()
        XCTAssertFalse(viewModel.isShowingCachedCopy)
        gate.open()
        await load.value
        XCTAssertEqual(viewModel.state, .loaded(samplePage))
        XCTAssertTrue(viewModel.isShowingCachedCopy)
        XCTAssertTrue(viewModel.hasFetched)
    }

    /// A load cancelled with the saved copy showing hasn't fetched, so the reader loads again on its next appear.
    func testACancelledPageLoadOverTheSavedCopyStillNeedsAFetch() async throws {
        let cache = try makeCache()
        try BrainCache.store(samplePage, server: cache.server, kind: "page", id: "p1", in: try XCTUnwrap(cache.context))
        let client = FakeBrainClient()
        client.pageResult = .failure(CancellationError())
        let viewModel = BrainPageViewModel(module: .wiki, id: "p1", client: client, cache: cache, onAPIError: { _ in })
        await viewModel.load()
        XCTAssertEqual(viewModel.page, samplePage)
        XCTAssertFalse(viewModel.isShowingCachedCopy)
        XCTAssertFalse(viewModel.hasFetched)
    }

    func testAListShowsItsSavedCopyUntilTheLiveListLandsAndPagesOnlyFromTheLiveOne() async throws {
        let cache = try makeCache()
        let saved = BrainList(items: [BrainItem(module: .wiki, id: "w1", date: "")], nextCursor: 1)
        try BrainCache.store(saved, server: cache.server, kind: "list:wiki", id: "", in: try XCTUnwrap(cache.context))
        let live = BrainList(items: [BrainItem(module: .wiki, id: "w1", date: ""), BrainItem(module: .wiki, id: "w2", date: "")],
                             nextCursor: 2)
        let client = FakeBrainClient()
        client.listResults = [.success(live), .success(BrainList(items: [BrainItem(module: .wiki, id: "w3", date: "")]))]
        let gate = Gate()
        client.firstListGate = gate
        let viewModel = BrainListViewModel(module: .wiki, client: client, cache: cache)
        let load = Task { await viewModel.load() }
        await gate.waitEntered()
        XCTAssertEqual(viewModel.list, saved)
        XCTAssertFalse(viewModel.isShowingCachedCopy)
        await viewModel.loadMore()
        XCTAssertEqual(client.listCalls.map(\.cursor), [nil], "the saved copy's cursor is never paged")
        gate.open()
        await load.value
        XCTAssertEqual(viewModel.list, live)
        XCTAssertTrue(viewModel.hasFetched)
        await viewModel.loadMore()
        XCTAssertEqual(client.listCalls.map(\.cursor), [nil, 2])
        XCTAssertEqual(viewModel.list?.items.map(\.id), ["w1", "w2", "w3"])
    }

    func testAListsOfflineNoteWaitsForTheFailedFetch() async throws {
        let cache = try makeCache()
        let saved = BrainList(items: [BrainItem(module: .wiki, id: "w1", date: "")], nextCursor: 1)
        try BrainCache.store(saved, server: cache.server, kind: "list:wiki", id: "", in: try XCTUnwrap(cache.context))
        let client = FakeBrainClient()
        client.listResults = [.failure(URLError(.notConnectedToInternet))]
        let gate = Gate()
        client.firstListGate = gate
        let viewModel = BrainListViewModel(module: .wiki, client: client, cache: cache)
        let load = Task { await viewModel.load() }
        await gate.waitEntered()
        XCTAssertFalse(viewModel.isShowingCachedCopy)
        gate.open()
        await load.value
        XCTAssertEqual(viewModel.state, .loaded(saved))
        XCTAssertTrue(viewModel.isShowingCachedCopy)
        await viewModel.loadMore()
        XCTAssertEqual(client.listCalls.count, 1, "a saved copy doesn't page")
    }

    func testTheHomeShowsItsSavedModulesUntilTheLiveOnesLand() async throws {
        let cache = try makeCache()
        let saved = [BrainModule(id: .wiki, title: "Wiki", count: 1)]
        let live = [BrainModule(id: .wiki, title: "Wiki", count: 2)]
        try BrainCache.store(saved, server: cache.server, kind: "modules", id: "", in: try XCTUnwrap(cache.context))
        let client = FakeBrainClient()
        client.modulesResult = .success(live)
        let gate = Gate()
        client.modulesGate = gate
        let viewModel = BrainHomeViewModel(client: client, cache: cache, onAPIError: { _ in })
        viewModel.showSavedCopy()
        XCTAssertEqual(viewModel.state, .loaded(saved))
        let load = Task { await viewModel.load() }
        await gate.waitEntered()
        XCTAssertFalse(viewModel.isShowingCachedCopy)
        gate.open()
        await load.value
        XCTAssertEqual(viewModel.state, .loaded(live))
        XCTAssertFalse(viewModel.isShowingCachedCopy)

        client.modulesGate = nil
        client.modulesResult = .failure(URLError(.notConnectedToInternet))
        await viewModel.load()
        XCTAssertEqual(viewModel.state, .loaded(live), "a failed refresh keeps what's shown")
        XCTAssertTrue(viewModel.isShowingCachedCopy)
    }

    func testTheHomesOfflineNoteWaitsForTheFailedFetch() async throws {
        let cache = try makeCache()
        let saved = [BrainModule(id: .wiki, title: "Wiki", count: 1)]
        try BrainCache.store(saved, server: cache.server, kind: "modules", id: "", in: try XCTUnwrap(cache.context))
        let client = FakeBrainClient()
        client.modulesResult = .failure(URLError(.notConnectedToInternet))
        let gate = Gate()
        client.modulesGate = gate
        let viewModel = BrainHomeViewModel(client: client, cache: cache, onAPIError: { _ in })
        let load = Task { await viewModel.load() }
        await gate.waitEntered()
        XCTAssertEqual(viewModel.state, .loaded(saved))
        XCTAssertFalse(viewModel.isShowingCachedCopy)
        gate.open()
        await load.value
        XCTAssertEqual(viewModel.state, .loaded(saved))
        XCTAssertTrue(viewModel.isShowingCachedCopy)
    }

    func testThePeopleHomeShowsItsSavedCopyFirst() async throws {
        let cache = try makeCache()
        let saved = BrainPeopleHome(due: [BrainPersonRow(id: "crm/contacts/Dara.md", title: "Dara", lastSeen: "2026-06-14")])
        try BrainCache.store(saved, server: cache.server, kind: "people-home", id: "", in: try XCTUnwrap(cache.context))
        let client = FakeBrainClient()
        let viewModel = BrainPeopleHomeViewModel(client: client, cache: cache)
        viewModel.showSavedCopy()
        XCTAssertFalse(viewModel.sections.isEmpty)
    }

    func testReviewStoreIsPerServer() {
        let store = makeReviewStore()
        let a = URL(string: "https://a.example")!
        let b = URL(string: "https://b.example")!
        let position = BrainReviewPosition(day: "2026-10-14", batch: 1, index: 2)
        store.save(position, for: a)
        XCTAssertEqual(store.position(for: a), position)
        XCTAssertNil(store.position(for: b))
        store.save(position, for: b)
        store.remove(for: a)
        XCTAssertNil(store.position(for: a))
        XCTAssertEqual(store.position(for: b), position)
    }
}

final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var entered = false
    private var opened = false
    private var enteredWaiter: CheckedContinuation<Void, Never>?
    private var openWaiter: CheckedContinuation<Void, Never>?

    /// Called by the fake: marks the request as started and suspends until `open()`.
    func pass() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            entered = true
            let waiter = enteredWaiter
            enteredWaiter = nil
            if opened { lock.unlock(); waiter?.resume(); continuation.resume(); return }
            openWaiter = continuation
            lock.unlock()
            waiter?.resume()
        }
    }

    func waitEntered() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if entered { lock.unlock(); continuation.resume(); return }
            enteredWaiter = continuation
            lock.unlock()
        }
    }

    func open() {
        lock.lock()
        opened = true
        let waiter = openWaiter
        openWaiter = nil
        lock.unlock()
        waiter?.resume()
    }
}

final class FakeBrainClient: BrainDataClient, @unchecked Sendable {
    private let lock = NSLock()
    private var _searchQueries: [String] = []
    private var _listCalls: [(tag: String?, cursor: Int?)] = []
    var modulesResult: Result<[BrainModule], Error> = .success([])
    var pageResult: Result<BrainPage, Error> = .failure(URLError(.badServerResponse))
    var homeResult: Result<BrainHome, Error> = .success(BrainHome())
    private var _pageCalls: [(id: String, hub: String?)] = []
    var pageCalls: [(id: String, hub: String?)] { lock.withLock { _pageCalls } }
    var listResults: [Result<BrainList, Error>] = []
    var failingSearches: Set<String> = []
    var pagedListGate: Gate?
    var modulesGate: Gate?
    var firstListGate: Gate?
    var pageGate: Gate?
    var shelfGate: Gate?

    var searchQueries: [String] { lock.withLock { _searchQueries } }
    var listCalls: [(tag: String?, cursor: Int?)] { lock.withLock { _listCalls } }

    func modules() async throws -> [BrainModule] {
        let result = modulesResult
        if let gate = modulesGate { await gate.pass() }
        return try result.get()
    }
    func list(module: BrainModuleID, tag: String?, cursor: Int?) async throws -> BrainList {
        let next: Result<BrainList, Error>? = lock.withLock {
            _listCalls.append((tag, cursor))
            return listResults.isEmpty ? nil : listResults.removeFirst()
        }
        if cursor != nil, let gate = pagedListGate { await gate.pass() }
        if cursor == nil, let gate = firstListGate { await gate.pass() }
        return try (next ?? .success(BrainList())).get()
    }
    func page(module: BrainModuleID, id: String, hub: String?) async throws -> BrainPage {
        let result = lock.withLock {
            _pageCalls.append((id, hub))
            return pageResult
        }
        if let gate = pageGate { await gate.pass() }
        return try result.get()
    }
    /// One answer per query; a query without one answers no results.
    var searchResults: [String: BrainSearchResult] = [:]
    var searchGate: Gate?
    func search(query: String, module: BrainModuleID?) async throws -> BrainSearchResult {
        lock.withLock { _searchQueries.append(query) }
        if failingSearches.contains(query) { throw URLError(.timedOut) }
        if let gate = searchGate { await gate.pass() }
        return searchResults[query] ?? BrainSearchResult()
    }
    private var _requestedBatches: [Int] = []
    var requestedBatches: [Int] { lock.withLock { _requestedBatches } }
    func home(batch: Int) async throws -> BrainHome {
        lock.withLock { _requestedBatches.append(batch) }
        return try homeResult.get()
    }
    var peopleHomeResult: Result<BrainPeopleHome, Error> = .success(BrainPeopleHome())
    func peopleHome() async throws -> BrainPeopleHome {
        try peopleHomeResult.get()
    }
    /// One answer per shelf page; a page without one answers an empty shelf.
    var shelfResults: [BrainShelfKind: Result<BrainShelf, Error>] = [:]
    private var _shelfCalls: [BrainShelfKind] = []
    var shelfCalls: [BrainShelfKind] { lock.withLock { _shelfCalls } }
    func shelf(kind: BrainShelfKind) async throws -> BrainShelf {
        let result = lock.withLock {
            _shelfCalls.append(kind)
            return shelfResults[kind]
        }
        if let gate = shelfGate { await gate.pass() }
        return try (result ?? .success(BrainShelf(kind: kind.rawValue))).get()
    }
    var logResult: Result<BrainPersonLogResult, Error> = .success(BrainPersonLogResult())
    private var _logged: [BrainPersonLogRequest] = []
    var logged: [BrainPersonLogRequest] { lock.withLock { _logged } }
    func logPerson(_ request: BrainPersonLogRequest) async throws -> BrainPersonLogResult {
        lock.withLock { _logged.append(request) }
        return try logResult.get()
    }
    var factsResult: Result<BrainPersonFactsResult, Error> = .success(BrainPersonFactsResult())
    private var _savedFacts: [BrainPersonFactsRequest] = []
    var savedFacts: [BrainPersonFactsRequest] { lock.withLock { _savedFacts } }
    func savePersonFacts(_ request: BrainPersonFactsRequest) async throws -> BrainPersonFactsResult {
        lock.withLock { _savedFacts.append(request) }
        return try factsResult.get()
    }
}
