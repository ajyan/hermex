import XCTest
import Foundation
@testable import HermesMobile

private final class FakeGoalsClient: GoalsDataClient, @unchecked Sendable {
    private let lock = NSLock()
    private var _log: [String] = []
    private var _checkIns: [GoalCheckInRequest] = []
    private var _clientIDs: [String] = []

    var homeResults: [Result<GoalsHome, Error>] = []
    var detailResults: [Result<GoalDetail, Error>] = []
    var checkInResults: [Result<GoalCheckInResult, Error>] = []

    /// When set, `checkIn` signals `started` and then waits on `release`.
    var gate: (started: AsyncStream<Void>.Continuation, release: AsyncStream<Void>)?
    /// Per-item gates for overlapping check-ins: the call signals `started` with its id, waits
    /// on its own release, then answers with its own result.
    var started: AsyncStream<String>.Continuation?
    var perItem: [String: (release: AsyncStream<Void>, result: Result<GoalCheckInResult, Error>)] = [:]

    var log: [String] { lock.withLock { _log } }
    var checkIns: [GoalCheckInRequest] { lock.withLock { _checkIns } }
    var clientIDs: [String] { lock.withLock { _clientIDs } }
    /// When set, `detail` signals `started` and then waits on `release` before answering.
    var detailGate: (started: AsyncStream<Void>.Continuation, release: AsyncStream<Void>)?

    private func next<T>(_ name: String, _ queue: inout [Result<T, Error>]) throws -> T {
        lock.lock(); defer { lock.unlock() }
        _log.append(name)
        guard !queue.isEmpty else { throw URLError(.badServerResponse) }
        return try (queue.count > 1 ? queue.removeFirst() : queue[0]).get()
    }

    /// Runs on the main actor while `home()` is being read, so a test can see what the screen
    /// shows in the meantime.
    var whileHomeReads: (@MainActor () -> Void)?

    func home() async throws -> GoalsHome {
        if let whileHomeReads { await whileHomeReads() }
        return try next("home", &homeResults)
    }
    func detail(slug: String) async throws -> GoalDetail {
        if let detailGate {
            detailGate.started.yield()
            for await _ in detailGate.release { break }
        }
        return try next("detail:\(slug)", &detailResults)
    }
    func confirmWeek(_ r: GoalWeekRequest) async throws -> GoalCheckInResult { throw URLError(.unsupportedURL) }
    func finish(_ r: GoalFinishRequest) async throws -> GoalRecord { throw URLError(.unsupportedURL) }
    func record(slug: String) async throws -> GoalRecord { throw URLError(.unsupportedURL) }
    func reopen(_ r: GoalReopenRequest) async throws -> GoalDetail { throw URLError(.unsupportedURL) }
    func saveReflection(_ r: GoalReflectionRequest) async throws -> GoalRecord { throw URLError(.unsupportedURL) }

    /// Per-item gates key commitments by id and daily checks by "check:<id>".
    func checkIn(_ r: GoalCheckInRequest, clientID: String) async throws -> GoalCheckInResult {
        lock.withLock {
            _checkIns.append(r)
            _clientIDs.append(clientID)
        }
        let id: String
        switch r {
        case .commitment(_, _, _, let c, _, _), .item(_, _, _, let c, _, _, _): id = c
        case .check(_, _, _, let c, _, _): id = "check:\(c)"
        }
        if let item = lock.withLock({ perItem[id] }) {
            started?.yield(id)
            for await _ in item.release { break }
            lock.withLock { _log.append("checkIn") }
            return try item.result.get()
        }
        if let gate {
            gate.started.yield()
            for await _ in gate.release { break }
        }
        return try next("checkIn", &checkInResults)
    }
}

private func detail() throws -> GoalDetail {
    try PrepDecoding.decode(GoalDetail.self, from: Data(GoalsModelsTests.detailJSON().utf8))
}

/// The detail fixture with tonight's stretch already done and the foot marked worse today.
private func checkedDetail() throws -> GoalDetail {
    var goal = try JSONSerialization.jsonObject(with: Data(GoalsModelsTests.detailJSON().utf8)) as! [String: Any]
    var week = goal["week"] as! [String: Any]
    var commitments = week["commitments"] as! [[String: Any]]
    commitments[0]["today"] = "done"
    commitments[0]["done"] = 1
    commitments[0]["remaining"] = 5
    week["commitments"] = commitments
    goal["week"] = week
    var checks = goal["daily_checks"] as! [[String: Any]]
    checks[0]["today"] = "worse"
    goal["daily_checks"] = checks
    return try PrepDecoding.decode(GoalDetail.self, from: JSONSerialization.data(withJSONObject: goal))
}

/// The detail fixture with commitment `index`'s fields replaced.
private func detail(commitment index: Int, _ fields: [String: Any]) throws -> GoalDetail {
    var goal = try JSONSerialization.jsonObject(with: Data(GoalsModelsTests.detailJSON().utf8)) as! [String: Any]
    var week = goal["week"] as! [String: Any]
    var commitments = week["commitments"] as! [[String: Any]]
    commitments[index].merge(fields) { $1 }
    week["commitments"] = commitments
    goal["week"] = week
    return try PrepDecoding.decode(GoalDetail.self, from: JSONSerialization.data(withJSONObject: goal))
}

/// A check-in response whose first commitment reports `done` completions and `today` status.
private func result(done: Int, today: String) throws -> GoalCheckInResult {
    let home = try JSONSerialization.jsonObject(with: Data(GoalsModelsTests.homeSample.utf8)) as! [String: Any]
    var goal = (home["goals"] as! [[String: Any]])[0]
    var week = goal["week"] as! [String: Any]
    var commitments = week["commitments"] as! [[String: Any]]
    commitments[0]["done"] = done
    commitments[0]["today"] = today
    week["commitments"] = commitments
    goal["week"] = week
    let body: [String: Any] = ["goal": goal, "streak": ["days": 4, "at_risk": false],
                               "today": "2026-10-13", "yesterday": "2026-10-12"]
    return try PrepDecoding.decode(GoalCheckInResult.self, from: JSONSerialization.data(withJSONObject: body))
}

@MainActor
final class GoalsViewModelsTests: XCTestCase {
    private func loadedViewModel(_ client: FakeGoalsClient) async throws -> GoalDetailViewModel {
        client.detailResults = [.success(try detail())]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        return vm
    }

    private func stretch(_ vm: GoalDetailViewModel) -> GoalCommitmentProgress? {
        guard case .loaded(let d) = vm.state else { return nil }
        return d.summary.week.commitments.first { $0.id == "stretch-pm" }
    }

    func testHeaderNamesTheGoalOnceLoaded() async throws {
        let client = FakeGoalsClient()
        client.detailResults = [.success(try detail())]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        XCTAssertEqual(vm.navigationTitle, "Goal")
        await vm.load()
        XCTAssertEqual(vm.navigationTitle, "Finish the NYC Marathon, uninjured")
    }

    func testGoalsHomeSeedsOnlyThatGoalOnThatServer() throws {
        let goal = try detail().summary
        let server = URL(string: "https://a.example")!
        GoalDetailSeed.offer(goal, server: server)
        XCTAssertEqual(GoalDetailSeed.summary(slug: goal.slug, server: server)?.title, goal.title)
        XCTAssertNil(GoalDetailSeed.summary(slug: goal.slug, server: URL(string: "https://b.example")!),
                     "another server's goal never wears this one's paper")
        XCTAssertNil(GoalDetailSeed.summary(slug: "other-goal", server: server))
    }

    func testLoadSwapPhaseIgnoresThePayload() throws {
        let one = BrainLoadState<GoalDetail>.loaded(try detail())
        XCTAssertEqual(one.phase, BrainLoadState<GoalDetail>.loaded(try detail()).phase)
        XCTAssertEqual(BrainLoadState<GoalDetail>.failed("a").phase, BrainLoadState<GoalDetail>.failed("b").phase)
        XCTAssertEqual(Set([BrainLoadState<GoalDetail>.loading.phase, one.phase,
                            BrainLoadState<GoalDetail>.unavailable.phase,
                            BrainLoadState<GoalDetail>.failed("a").phase]).count, 4)
    }

    func testYesterdayIsOfferedOnceTheGoalHadBegun() throws {
        let started = try detail()  // first day Oct 10, yesterday Oct 12
        XCTAssertTrue(GoalDetailViewModel.canCheckInYesterday(started))
        var json = try JSONSerialization.jsonObject(with: Data(GoalsModelsTests.detailJSON().utf8)) as! [String: Any]
        json["heatmap"] = [["date": "2026-10-13", "status": "none"]]
        let dayOne = try PrepDecoding.decode(GoalDetail.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(GoalDetailViewModel.canCheckInYesterday(dayOne), "a goal begun today has no yesterday")
        json["heatmap"] = []
        let noHistory = try PrepDecoding.decode(GoalDetail.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(GoalDetailViewModel.canCheckInYesterday(noHistory))
    }

    func testYesterdayPickerWritesToYesterday() async throws {
        let client = FakeGoalsClient()
        let vm = try await loadedViewModel(client)
        XCTAssertTrue(vm.canCheckInYesterday)
        vm.day = .yesterday
        client.checkInResults = [.failure(URLError(.notConnectedToInternet))]
        await vm.checkIn(commitment: "stretch-pm", status: .done)
        XCTAssertEqual(client.checkIns.first, .commitment(slug: "nyc-marathon-2026", date: "2026-10-12", asOf: "2026-10-13",
                                                          id: "stretch-pm", status: .done))
    }

    func testHome404IsUnavailable() async {
        let client = FakeGoalsClient()
        client.homeResults = [.failure(APIError.http(statusCode: 404, body: nil))]
        let vm = GoalsHomeViewModel(client: client)
        await vm.load()
        XCTAssertEqual(vm.state, .unavailable)
        XCTAssertFalse(vm.offersNewGoal)
    }

    func testNewGoalIsOfferedOnceGoalsLoadEvenWithNone() async throws {
        let client = FakeGoalsClient()
        client.homeResults = [.success(try PrepDecoding.decode(GoalsHome.self, from: Data(#"{"today":"2026-10-15"}"#.utf8)))]
        let vm = GoalsHomeViewModel(client: client)
        XCTAssertFalse(vm.offersNewGoal)
        await vm.load()
        XCTAssertTrue(vm.offersNewGoal)
    }

    func testNewGoalDraftNamesTheInterviewSkill() {
        XCTAssertTrue(GoalsCopy.newGoalDraft.contains("goal-interview"))
    }

    func testCheckInSendsServerDates() async throws {
        let client = FakeGoalsClient()
        client.checkInResults = [.success(try result(done: 1, today: "done"))]
        let vm = try await loadedViewModel(client)
        vm.day = .yesterday
        await vm.checkIn(commitment: "stretch-pm", status: .done)
        vm.day = .today
        await vm.checkIn(commitment: "stretch-pm", status: .min)
        XCTAssertEqual(client.checkIns, [
            .commitment(slug: "nyc-marathon-2026", date: "2026-10-12", asOf: "2026-10-13", id: "stretch-pm", status: .done),
            .commitment(slug: "nyc-marathon-2026", date: "2026-10-13", asOf: "2026-10-13", id: "stretch-pm", status: .min),
        ])
    }

    /// The hero's dots check in for their own day, whichever day the Today section shows.
    func testHeroDotChecksInItsOwnDayWhateverTheSectionShows() async throws {
        let client = FakeGoalsClient()
        client.checkInResults = [.success(try result(done: 1, today: "done"))]
        let vm = try await loadedViewModel(client)
        vm.day = .today
        await vm.checkIn(commitment: "stretch-pm", status: .done, day: .yesterday)
        XCTAssertEqual(vm.day, .today, "the section keeps its day")
        XCTAssertEqual(client.checkIns, [
            .commitment(slug: "nyc-marathon-2026", date: "2026-10-12", asOf: "2026-10-13", id: "stretch-pm", status: .done),
        ])
    }

    func testOptimisticUpdateThenServerSummaryWins() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<Void>.makeStream()
        let (release, releaseCont) = AsyncStream<Void>.makeStream()
        client.gate = (startedCont, release)
        client.checkInResults = [.success(try result(done: 3, today: "done"))]
        let vm = try await loadedViewModel(client)
        let tap = Task { await vm.checkIn(commitment: "stretch-pm", status: .done) }
        for await _ in started { break }
        XCTAssertEqual(stretch(vm)?.today, .done)
        XCTAssertEqual(stretch(vm)?.done, 1)
        XCTAssertEqual(stretch(vm)?.remaining, 5)
        XCTAssertTrue(vm.isPending(.commitment("stretch-pm")))
        releaseCont.yield()
        await tap.value
        // The optimistic 1 gives way to the server: its reloaded detail reports 0.
        XCTAssertEqual(stretch(vm)?.done, 0)
        XCTAssertFalse(vm.isPending(.commitment("stretch-pm")))
        guard case .loaded(let d) = vm.state else { return XCTFail("not loaded") }
        XCTAssertEqual(d.streak.days, 1)
    }

    func testFailureRollsBackAndSetsError() async throws {
        let client = FakeGoalsClient()
        client.checkInResults = [.failure(URLError(.notConnectedToInternet))]
        let vm = try await loadedViewModel(client)
        await vm.checkIn(commitment: "stretch-pm", status: .done)
        XCTAssertNil(stretch(vm)?.today)
        XCTAssertEqual(stretch(vm)?.done, 0)
        XCTAssertEqual(vm.error, "Couldn't save. Try again.")
        XCTAssertEqual(vm.errorRow, .commitment("stretch-pm"), "the error shows at the row that failed")
        XCTAssertTrue(vm.pending.isEmpty)
    }

    func testFailedCheckSaysSoAtItsSectionAndAReloadErrorIsScreenWide() async throws {
        let client = FakeGoalsClient()
        client.checkInResults = [.failure(URLError(.notConnectedToInternet))]
        let vm = try await loadedViewModel(client)
        await vm.checkIn(check: "foot", value: "worse")
        XCTAssertEqual(vm.errorRow, .check("foot"))
        client.detailResults = [.failure(URLError(.timedOut))]
        await vm.load()
        XCTAssertEqual(vm.error, GoalDetailViewModel.refreshFailed)
        XCTAssertNil(vm.errorRow, "a failed refresh isn't any one row's")
    }

    func testConflictReloads() async throws {
        let client = FakeGoalsClient()
        client.checkInResults = [.failure(APIError.http(statusCode: 409, body: nil))]
        let vm = try await loadedViewModel(client)
        await vm.checkIn(commitment: "stretch-pm", status: .done)
        XCTAssertEqual(client.log, ["detail:nyc-marathon-2026", "checkIn", "detail:nyc-marathon-2026"])
        XCTAssertEqual(vm.error, "The day changed. Check in again.")
        // The reload replaces the optimistic tap with the server's state.
        XCTAssertNil(stretch(vm)?.today)
        XCTAssertEqual(stretch(vm)?.done, 0)
        XCTAssertTrue(vm.pending.isEmpty)
    }

    func testSuccessReloadsDetailSoHistoryIsFresh() async throws {
        let client = FakeGoalsClient()
        client.checkInResults = [.success(try result(done: 1, today: "done"))]
        let vm = try await loadedViewModel(client)
        await vm.checkIn(commitment: "stretch-pm", status: .done)
        XCTAssertEqual(client.log, ["detail:nyc-marathon-2026", "checkIn", "detail:nyc-marathon-2026"])
    }

    func testClearIsOptimisticAndPostsClear() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<Void>.makeStream()
        let (release, releaseCont) = AsyncStream<Void>.makeStream()
        client.gate = (startedCont, release)
        client.detailResults = [.success(try checkedDetail())]
        client.checkInResults = [.success(try result(done: 0, today: "done"))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        vm.day = .today
        let tap = Task { await vm.checkIn(commitment: "stretch-pm", status: .clear) }
        for await _ in started { break }
        XCTAssertNil(stretch(vm)?.today)
        XCTAssertEqual(stretch(vm)?.done, 0)
        XCTAssertEqual(stretch(vm)?.remaining, 6)
        releaseCont.yield()
        await tap.value
        XCTAssertEqual(client.checkIns, [
            .commitment(slug: "nyc-marathon-2026", date: "2026-10-13", asOf: "2026-10-13", id: "stretch-pm", status: .clear),
        ])
    }

    func testClearFailureRestoresTheCheck() async throws {
        let client = FakeGoalsClient()
        client.detailResults = [.success(try checkedDetail())]
        client.checkInResults = [.failure(URLError(.notConnectedToInternet))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        vm.day = .today
        await vm.checkIn(commitment: "stretch-pm", status: .clear)
        XCTAssertEqual(stretch(vm)?.today, .done)
        XCTAssertEqual(stretch(vm)?.done, 1)
        XCTAssertEqual(vm.error, "Couldn't save. Try again.")
    }

    func testClearDailyCheck() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<Void>.makeStream()
        let (release, releaseCont) = AsyncStream<Void>.makeStream()
        client.gate = (startedCont, release)
        client.detailResults = [.success(try checkedDetail())]
        client.checkInResults = [.success(try result(done: 1, today: "done"))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        vm.day = .today
        let tap = Task { await vm.checkIn(check: "foot", value: GoalCheckValue.clear) }
        for await _ in started { break }
        guard case .loaded(let d) = vm.state else { return XCTFail("not loaded") }
        XCTAssertNil(d.summary.dailyChecks.first?.today)
        releaseCont.yield()
        await tap.value
        XCTAssertEqual(client.checkIns, [.check(slug: "nyc-marathon-2026", date: "2026-10-13", asOf: "2026-10-13", id: "foot", value: "clear")])
    }

    func testDoubleTapPostsOnce() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<Void>.makeStream()
        let (release, releaseCont) = AsyncStream<Void>.makeStream()
        client.gate = (startedCont, release)
        client.checkInResults = [.success(try result(done: 1, today: "done"))]
        let vm = try await loadedViewModel(client)
        let first = Task { await vm.checkIn(commitment: "stretch-pm", status: .done) }
        for await _ in started { break }
        await vm.checkIn(commitment: "stretch-pm", status: .miss)
        releaseCont.yield()
        await first.value
        XCTAssertEqual(client.checkIns.count, 1)
    }

    func testFailedCheckInRollsBackOnlyItself() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<String>.makeStream()
        let (releaseA, releaseACont) = AsyncStream<Void>.makeStream()
        let (releaseB, releaseBCont) = AsyncStream<Void>.makeStream()
        client.started = startedCont
        client.perItem = [
            "stretch-pm": (releaseA, .failure(URLError(.notConnectedToInternet))),
            "long-run": (releaseB, .success(try result(done: 0, today: "done"))),
        ]
        // The reload after the run's check-in reports it saved.
        client.detailResults = [.success(try detail()),
                                .success(try detail(commitment: 1, ["today": "done", "done": 1, "remaining": 0, "hit": true]))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        vm.day = .today
        var calls = started.makeAsyncIterator()
        let a = Task { await vm.checkIn(commitment: "stretch-pm", status: .done) }
        _ = await calls.next()
        let b = Task { await vm.checkIn(commitment: "long-run", status: .done) }
        _ = await calls.next()
        releaseBCont.yield()
        await b.value
        releaseACont.yield()
        await a.value
        guard case .loaded(let d) = vm.state else { return XCTFail("not loaded") }
        let run = d.summary.week.commitments.first { $0.id == "long-run" }
        XCTAssertEqual(run?.today, .done)
        XCTAssertEqual(run?.done, 1)
        XCTAssertNil(stretch(vm)?.today)
        XCTAssertEqual(stretch(vm)?.done, 0)
        XCTAssertEqual(vm.error, "Couldn't save. Try again.")
    }

    func testOverrideSourceDayThenClear() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<Void>.makeStream()
        let (release, releaseCont) = AsyncStream<Void>.makeStream()
        client.gate = (startedCont, release)
        // Prep counted today (the 13th) as done; the reload after the override reports the miss.
        let source: [String: Any] = ["source": "prep.days", "source_days": ["2026-10-13"], "done": 1, "remaining": 5]
        client.detailResults = [
            .success(try detail(commitment: 0, source)),
            .success(try detail(commitment: 0, source.merging(["today": "miss", "done": 0, "missed": 1]) { $1 })),
        ]
        client.checkInResults = [.success(try result(done: 0, today: "miss"))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        vm.day = .today
        XCTAssertEqual(stretch(vm)?.done, 1)
        let override = Task { await vm.checkIn(commitment: "stretch-pm", status: .miss) }
        for await _ in started { break }
        XCTAssertEqual(stretch(vm)?.today, .miss)
        XCTAssertEqual(stretch(vm)?.done, 0, "the override takes the day back from the source")
        XCTAssertEqual(stretch(vm)?.missed, 1)
        releaseCont.yield()
        await override.value
        client.gate = nil
        await vm.checkIn(commitment: "stretch-pm", status: .clear)
        XCTAssertEqual(client.checkIns, [
            .commitment(slug: "nyc-marathon-2026", date: "2026-10-13", asOf: "2026-10-13", id: "stretch-pm", status: .miss),
            .commitment(slug: "nyc-marathon-2026", date: "2026-10-13", asOf: "2026-10-13", id: "stretch-pm", status: .clear),
        ])
    }

    func testAddAndRemoveItemUseTheSelectedDay() async throws {
        let client = FakeGoalsClient()
        let item: [String: Any] = ["unit": "item", "target": 5, "done": 1,
                                   "items": [["date": "2026-10-12", "note": "Acme"]]]
        client.detailResults = [.success(try detail(commitment: 0, item))]
        client.checkInResults = [.success(try result(done: 1, today: "done"))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        vm.day = .yesterday
        await vm.addItem(commitment: "stretch-pm", note: "Anthropic")
        await vm.removeLastItem(commitment: "stretch-pm")
        XCTAssertEqual(client.checkIns, [
            .item(slug: "nyc-marathon-2026", date: "2026-10-12", asOf: "2026-10-13", id: "stretch-pm", n: 1, note: "Anthropic"),
            .item(slug: "nyc-marathon-2026", date: "2026-10-12", asOf: "2026-10-13", id: "stretch-pm", n: -1, note: nil),
        ])
    }

    func testClearingAnOverBudgetSkipMovesMissed() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<Void>.makeStream()
        let (release, releaseCont) = AsyncStream<Void>.makeStream()
        client.gate = (startedCont, release)
        // One skip allowed; yesterday's skip used it, so today's counted as a miss.
        client.detailResults = [.success(try detail(commitment: 0, ["today": "skip", "yesterday": "skip", "skipped": 1, "missed": 1]))]
        client.checkInResults = [.success(try result(done: 0, today: "done"))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        vm.day = .today
        let tap = Task { await vm.checkIn(commitment: "stretch-pm", status: .clear) }
        for await _ in started { break }
        XCTAssertNil(stretch(vm)?.today)
        XCTAssertEqual(stretch(vm)?.skipped, 1)
        XCTAssertEqual(stretch(vm)?.missed, 0)
        releaseCont.yield()
        await tap.value
    }

    func testClearingABudgetedSkipKeepsMisses() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<Void>.makeStream()
        let (release, releaseCont) = AsyncStream<Void>.makeStream()
        client.gate = (startedCont, release)
        client.detailResults = [.success(try detail(commitment: 0, ["today": "skip", "yesterday": "miss", "skipped": 1, "missed": 1]))]
        client.checkInResults = [.success(try result(done: 0, today: "done"))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        vm.day = .today
        let tap = Task { await vm.checkIn(commitment: "stretch-pm", status: .clear) }
        for await _ in started { break }
        XCTAssertEqual(stretch(vm)?.skipped, 0)
        XCTAssertEqual(stretch(vm)?.missed, 1)
        releaseCont.yield()
        await tap.value
    }

    func testFailedReloadKeepsTheLoadedGoal() async throws {
        let client = FakeGoalsClient()
        client.detailResults = [.success(try detail()), .failure(URLError(.timedOut))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        await vm.load()
        XCTAssertEqual(stretch(vm)?.id, "stretch-pm")
        XCTAssertEqual(vm.error, GoalDetailViewModel.refreshFailed)
    }

    func testFirstLoadFailureShowsTheError() async {
        let client = FakeGoalsClient()
        client.detailResults = [.failure(URLError(.timedOut))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        guard case .failed = vm.state else { return XCTFail("expected failed, got \(vm.state)") }
    }

    func testFailedHomeReloadKeepsTheLoadedHome() async throws {
        let client = FakeGoalsClient()
        let home = try PrepDecoding.decode(GoalsHome.self, from: Data(GoalsModelsTests.homeSample.utf8))
        client.homeResults = [.success(home), .failure(URLError(.timedOut)), .success(home)]
        let vm = GoalsHomeViewModel(client: client)
        await vm.load()
        XCTAssertFalse(vm.refreshFailed)
        await vm.load()
        XCTAssertEqual(vm.state, .loaded(home))
        XCTAssertTrue(vm.refreshFailed, "the kept goals say the refresh failed")
        await vm.load()
        XCTAssertFalse(vm.refreshFailed)
    }

    func testTryAgainShowsThePlaceholderWhileItReads() async throws {
        let client = FakeGoalsClient()
        let home = try PrepDecoding.decode(GoalsHome.self, from: Data(GoalsModelsTests.homeSample.utf8))
        client.homeResults = [.failure(URLError(.timedOut)), .success(home)]
        let vm = GoalsHomeViewModel(client: client)
        await vm.load()
        guard case .failed = vm.state else { return XCTFail("expected failed, got \(vm.state)") }

        var shownWhileReading: [BrainLoadState<GoalsHome>] = []
        client.whileHomeReads = { shownWhileReading.append(vm.state) }
        await vm.load()
        XCTAssertEqual(shownWhileReading, [.loading], "Try again goes back to the placeholder, not a still failure")
        XCTAssertEqual(vm.state, .loaded(home))
    }

    func testKeptGoalsOpenDrawnAndRefreshInPlace() async throws {
        let cache = ModuleHomeCache().slot(for: URL(string: "https://home.example.com")!)
        let home = try PrepDecoding.decode(GoalsHome.self, from: Data(GoalsModelsTests.homeSample.utf8))
        let opener = FakeGoalsClient()
        opener.homeResults = [.success(home)]
        let earlier = GoalsHomeViewModel(client: opener, cache: cache)
        XCTAssertEqual(earlier.state, .loading, "nothing kept yet: a true first load")
        await earlier.load()

        // The next open starts on the kept goals, and the refresh lands under them.
        var fresh = home
        fresh.streak = GoalStreak(days: home.streak.days + 1, atRisk: false)
        let client = FakeGoalsClient()
        client.homeResults = [.success(fresh)]
        let vm = GoalsHomeViewModel(client: client, cache: cache)
        XCTAssertEqual(vm.state, .loaded(home))
        XCTAssertTrue(vm.offersNewGoal)
        var shownWhileReading: [BrainLoadState<GoalsHome>] = []
        client.whileHomeReads = { shownWhileReading.append(vm.state) }
        await vm.load()
        XCTAssertEqual(shownWhileReading, [.loaded(home)], "the placeholder never shows over kept goals")
        XCTAssertEqual(vm.state, .loaded(fresh))
    }

    /// Goals home hands the widget what a load answered, so `load` says whether it did: goals
    /// kept from an earlier read, under a failed or cancelled one, are never written to it.
    func testLoadSaysWhetherTheServerAnswered() async throws {
        let cache = ModuleHomeCache().slot(for: URL(string: "https://home.example.com")!)
        let home = try PrepDecoding.decode(GoalsHome.self, from: Data(GoalsModelsTests.homeSample.utf8))
        cache.save(home)
        let client = FakeGoalsClient()
        client.homeResults = [.failure(URLError(.timedOut)), .success(home), .success(home)]
        let vm = GoalsHomeViewModel(client: client, cache: cache)

        let failed = await vm.load()
        XCTAssertFalse(failed, "a failed read over kept goals answered nothing")
        XCTAssertEqual(vm.state, .loaded(home))
        XCTAssertTrue(vm.refreshFailed)

        var cancelled: Task<Bool, Never>?
        client.whileHomeReads = { cancelled?.cancel() }
        cancelled = Task { await vm.load() }
        let afterCancel = await cancelled?.value
        XCTAssertEqual(afterCancel, false, "a read cancelled on the way answered nothing")
        XCTAssertEqual(vm.state, .loaded(home))

        client.whileHomeReads = nil
        let answered = await vm.load()
        XCTAssertTrue(answered)
        XCTAssertFalse(vm.refreshFailed)
    }

    func testGoalsKeptForOneServerNeverOpenUnderAnother() async throws {
        let caches = ModuleHomeCache()
        let home = try PrepDecoding.decode(GoalsHome.self, from: Data(GoalsModelsTests.homeSample.utf8))
        let client = FakeGoalsClient()
        client.homeResults = [.success(home)]
        await GoalsHomeViewModel(client: client, cache: caches.slot(for: URL(string: "https://home.example.com")!)).load()

        let other = GoalsHomeViewModel(client: FakeGoalsClient(),
                                       cache: caches.slot(for: URL(string: "https://work.example.com")!))
        XCTAssertEqual(other.state, .loading)
        XCTAssertFalse(other.offersNewGoal)

        // A server that stops serving goals drops what was kept for it.
        let gone = FakeGoalsClient()
        gone.homeResults = [.failure(APIError.http(statusCode: 404, body: nil))]
        let same = GoalsHomeViewModel(client: gone, cache: caches.slot(for: URL(string: "https://home.example.com")!))
        XCTAssertEqual(same.state, .loaded(home))
        await same.load()
        XCTAssertEqual(same.state, .unavailable)
        XCTAssertEqual(GoalsHomeViewModel(client: FakeGoalsClient(),
                                          cache: caches.slot(for: URL(string: "https://home.example.com")!)).state, .loading)
    }

    /// The calendar draws from the view model's prepared model, which a tap in flight reaches too.
    func testCalendarShowsATapInFlightAndDropsItOnFailure() async throws {
        let client = FakeGoalsClient()
        var json = try JSONSerialization.jsonObject(with: Data(GoalsModelsTests.detailJSON().utf8)) as! [String: Any]
        json["today"] = "2026-10-13"
        json["yesterday"] = "2026-10-12"
        json["heatmap"] = [["date": "2026-10-12", "status": "none"], ["date": "2026-10-13", "status": "none"]]
        var week = json["week"] as! [String: Any]
        week["days"] = (12...18).map { ["date": "2026-10-\($0)", "status": "none"] }
        json["week"] = week
        client.detailResults = [.success(try PrepDecoding.decode(GoalDetail.self, from: JSONSerialization.data(withJSONObject: json)))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        let todayCell = { vm.calendar.slots.first { $0.id == "2026-10-13" }?.day?.status }
        XCTAssertEqual(todayCell(), GoalStatus.none)
        let gate = (started: AsyncStream<Void>.makeStream(), release: AsyncStream<Void>.makeStream())
        client.gate = (gate.started.continuation, gate.release.stream)
        client.checkInResults = [.failure(URLError(.notConnectedToInternet))]
        let tap = Task { await vm.checkIn(commitment: "stretch-pm", status: .done) }
        var started = gate.started.stream.makeAsyncIterator()
        _ = await started.next()
        XCTAssertEqual(todayCell(), .done, "the calendar shows the tap at once")
        XCTAssertEqual(vm.calendar.shown, 1)
        gate.release.continuation.yield()
        await tap.value
        XCTAssertEqual(todayCell(), GoalStatus.none, "and drops it with the tap")
    }

    func testConflictWithFailedReloadUndoesTheTap() async throws {
        let client = FakeGoalsClient()
        client.checkInResults = [.failure(APIError.http(statusCode: 409, body: nil))]
        let vm = try await loadedViewModel(client)
        client.detailResults = [.failure(URLError(.notConnectedToInternet))]
        await vm.checkIn(commitment: "stretch-pm", status: .done)
        XCTAssertNil(stretch(vm)?.today, "nothing was saved, so nothing shows as saved")
        XCTAssertEqual(stretch(vm)?.done, 0)
        XCTAssertEqual(vm.error, "The day changed. Check in again.")
    }

    func testACommitmentAndACheckSharingAnIdStayApart() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<String>.makeStream()
        let (releaseRow, releaseRowCont) = AsyncStream<Void>.makeStream()
        let (releaseCheck, releaseCheckCont) = AsyncStream<Void>.makeStream()
        client.started = startedCont
        client.perItem = [
            "foot": (releaseRow, .failure(URLError(.notConnectedToInternet))),
            "check:foot": (releaseCheck, .success(try result(done: 0, today: "done"))),
        ]
        client.detailResults = [.success(try detail(commitment: 0, ["id": "foot"]))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        var calls = started.makeAsyncIterator()
        let row = Task { await vm.checkIn(commitment: "foot", status: .done) }
        _ = await calls.next()
        let check = Task { await vm.checkIn(check: "foot", value: "worse") }
        _ = await calls.next()
        XCTAssertEqual(client.checkIns.count, 2, "the commitment's tap doesn't block the check")
        releaseRowCont.yield()
        await row.value
        guard case .loaded(let d) = vm.state else { return XCTFail("not loaded") }
        XCTAssertNil(d.summary.week.commitments.first { $0.id == "foot" }?.today, "the failed tap rolls back")
        XCTAssertEqual(d.summary.dailyChecks.first?.today, "worse", "the check's tap still shows")
        XCTAssertTrue(vm.isPending(.check("foot")))
        XCTAssertFalse(vm.isPending(.commitment("foot")))
        releaseCheckCont.yield()
        await check.value
    }

    func testRowsFreeOnAnswerAndOneReloadFollowsTheLastTap() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<String>.makeStream()
        let (releaseA, releaseACont) = AsyncStream<Void>.makeStream()
        let (releaseB, releaseBCont) = AsyncStream<Void>.makeStream()
        client.started = startedCont
        client.perItem = [
            "stretch-pm": (releaseA, .success(try result(done: 1, today: "done"))),
            "long-run": (releaseB, .success(try result(done: 1, today: "done"))),
        ]
        let vm = try await loadedViewModel(client)
        var calls = started.makeAsyncIterator()
        let a = Task { await vm.checkIn(commitment: "stretch-pm", status: .done) }
        _ = await calls.next()
        let b = Task { await vm.checkIn(commitment: "long-run", status: .done) }
        _ = await calls.next()
        releaseACont.yield()
        await a.value
        XCTAssertFalse(vm.isPending(.commitment("stretch-pm")), "free as soon as its post answers")
        XCTAssertTrue(vm.isPending(.commitment("long-run")))
        let (reloadStarted, reloadStartedCont) = AsyncStream<Void>.makeStream()
        let (reloadRelease, reloadReleaseCont) = AsyncStream<Void>.makeStream()
        client.detailGate = (reloadStartedCont, reloadRelease)
        releaseBCont.yield()
        for await _ in reloadStarted { break }
        XCTAssertTrue(vm.pending.isEmpty, "no spinner while the full detail reloads")
        reloadReleaseCont.yield()
        await b.value
        XCTAssertEqual(client.log, ["detail:nyc-marathon-2026", "checkIn", "checkIn", "detail:nyc-marathon-2026"])
    }

    func testReloadDuringATapKeepsTheTap() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<Void>.makeStream()
        let (release, releaseCont) = AsyncStream<Void>.makeStream()
        client.gate = (startedCont, release)
        client.checkInResults = [.success(try result(done: 1, today: "done"))]
        let vm = try await loadedViewModel(client)
        let tap = Task { await vm.checkIn(commitment: "stretch-pm", status: .done) }
        for await _ in started { break }
        await vm.load()  // a pull to refresh lands mid-tap with the server's pre-tap state
        XCTAssertEqual(stretch(vm)?.today, .done)
        XCTAssertEqual(stretch(vm)?.done, 1)
        XCTAssertTrue(vm.isPending(.commitment("stretch-pm")))
        releaseCont.yield()
        await tap.value
    }

    func testAddItemSaysWhetherTheServerTookIt() async throws {
        let client = FakeGoalsClient()
        let item: [String: Any] = ["unit": "item", "target": 5, "done": 0, "items": []]
        client.detailResults = [.success(try detail(commitment: 0, item))]
        client.checkInResults = [.failure(URLError(.notConnectedToInternet))]
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client)
        await vm.load()
        let failed = await vm.addItem(commitment: "stretch-pm", note: "Anthropic")
        XCTAssertFalse(failed)
        client.checkInResults = [.success(try result(done: 1, today: "done"))]
        let saved = await vm.addItem(commitment: "stretch-pm", note: "Anthropic")
        XCTAssertTrue(saved)
    }

    func testUndoAndAddNoteUseTheDayTheItemWasCounted() async throws {
        let client = FakeGoalsClient()
        let item: [String: Any] = ["unit": "item", "target": 5, "done": 0, "items": []]
        client.detailResults = [.success(try detail(commitment: 0, item))]
        client.checkInResults = [.success(try result(done: 1, today: "done"))]
        var changes = 0
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client, onChange: { changes += 1 })
        await vm.load()
        vm.day = .yesterday
        await vm.addItem(commitment: "stretch-pm", note: nil)
        vm.day = .today
        XCTAssertEqual(vm.recentItems.date(for: .commitment("stretch-pm")), "2026-10-12")
        await vm.undoItem(commitment: "stretch-pm")
        let noted = await vm.noteItem(commitment: "stretch-pm", date: "2026-10-12", note: "Acme")
        XCTAssertEqual(noted, .saved)
        XCTAssertEqual(client.checkIns, [
            .item(slug: "nyc-marathon-2026", date: "2026-10-12", asOf: "2026-10-13", id: "stretch-pm", n: 1, note: nil),
            .item(slug: "nyc-marathon-2026", date: "2026-10-12", asOf: "2026-10-13", id: "stretch-pm", n: -1, note: nil),
            .item(slug: "nyc-marathon-2026", date: "2026-10-12", asOf: "2026-10-13", id: "stretch-pm", n: -1, note: nil),
            .item(slug: "nyc-marathon-2026", date: "2026-10-12", asOf: "2026-10-13", id: "stretch-pm", n: 1, note: "Acme"),
        ])
        XCTAssertEqual(client.log.filter { $0.hasPrefix("detail") }.count, 4,
                       "one load, then one reload per +1 and Undo, and one for both halves of Add note")
        XCTAssertEqual(changes, 3)
    }

    func testSavedTapsRefreshTheWidgetOnceTheLastLands() async throws {
        let client = FakeGoalsClient()
        let (started, startedCont) = AsyncStream<String>.makeStream()
        let (releaseA, releaseACont) = AsyncStream<Void>.makeStream()
        let (releaseB, releaseBCont) = AsyncStream<Void>.makeStream()
        client.started = startedCont
        client.perItem = [
            "stretch-pm": (releaseA, .success(try result(done: 1, today: "done"))),
            "long-run": (releaseB, .failure(URLError(.timedOut))),
        ]
        client.detailResults = [.success(try detail())]
        var changes = 0
        let vm = GoalDetailViewModel(slug: "nyc-marathon-2026", client: client, onChange: { changes += 1 })
        await vm.load()
        var calls = started.makeAsyncIterator()
        let a = Task { await vm.checkIn(commitment: "stretch-pm", status: .done) }
        _ = await calls.next()
        let b = Task { await vm.checkIn(commitment: "long-run", status: .done) }
        _ = await calls.next()
        releaseACont.yield()
        await a.value
        XCTAssertEqual(changes, 0, "waits for the last tap in flight")
        releaseBCont.yield()
        await b.value
        XCTAssertEqual(changes, 1)
    }

    func testEachTapSendsItsOwnClientID() async throws {
        let client = FakeGoalsClient()
        client.checkInResults = [.success(try result(done: 1, today: "done"))]
        let vm = try await loadedViewModel(client)
        await vm.checkIn(commitment: "stretch-pm", status: .done)
        await vm.checkIn(commitment: "stretch-pm", status: .clear)
        let ids = client.clientIDs
        XCTAssertEqual(ids.count, 2)
        XCTAssertNotEqual(ids[0], ids[1])
        for id in ids {
            XCTAssertTrue((1...64).contains(id.count))
            XCTAssertNil(id.range(of: "[^A-Za-z0-9-]", options: .regularExpression), id)
        }
    }

    func testCheckValuePostsCheckShape() async throws {
        let client = FakeGoalsClient()
        client.checkInResults = [.success(try result(done: 0, today: "done"))]
        let vm = try await loadedViewModel(client)
        vm.day = .today
        await vm.checkIn(check: "foot", value: "worse")
        XCTAssertEqual(client.checkIns, [.check(slug: "nyc-marathon-2026", date: "2026-10-13", asOf: "2026-10-13", id: "foot", value: "worse")])
    }
}

final class GoalsCopyTests: XCTestCase {
    func testShortName() {
        XCTAssertEqual(GoalsCopy.shortName("Nightly stretch (knee hugs, figure-4 twists, open books)"), "Stretch")
        XCTAssertEqual(GoalsCopy.shortName("Saturday taper run (~12 mi easy)"), "Run")
    }

    func testAgentGoalsFoldToOneLine() {
        XCTAssertEqual(GoalsCopy.agentGoalsLine(1), "Atlas's projects · 1")
        XCTAssertEqual(GoalsCopy.agentGoalsLine(2), "Atlas's projects · 2")
    }

    func testStreakLineSaysWhenAtRisk() {
        XCTAssertEqual(GoalsCopy.streakLine(GoalStreak(days: 0, atRisk: true)), "Show up today to start a streak")
        XCTAssertEqual(GoalsCopy.streakLine(GoalStreak(days: 12)), "12-day show-up streak")
        XCTAssertEqual(GoalsCopy.streakLine(GoalStreak(days: 1, atRisk: true)),
                       "1-day show-up streak · show up today to keep it")
    }

    func testItemRowCopy() throws {
        let row = try PrepDecoding.decode(GoalCommitmentProgress.self, from: Data(("""
            {"id":"outreach","action":"Outreach","target":5,"done":4,"unit":"item","items":[
            {"date":"2026-10-12","note":"A"},{"date":"2026-10-12"},{"date":"2026-10-13","note":"B"},
            {"date":"2026-10-13","note":"C"},{"date":"2026-10-14","note":"D"}]}
            """).utf8))
        XCTAssertEqual(GoalItemCopy.noteLine(row), "D · C · B", "the three latest notes, newest first")
        XCTAssertEqual(GoalItemCopy.spoken(row), "Outreach: 4 of 5 this week")
        XCTAssertNil(GoalItemCopy.noteLine(try PrepDecoding.decode(GoalCommitmentProgress.self, from: Data(#"{"id":"x","unit":"item"}"#.utf8))))
    }

    func testRelativeDay() {
        XCTAssertEqual(GoalsCopy.relativeDay("2026-10-17", today: "2026-10-10"), "in 7 days")
        XCTAssertEqual(GoalsCopy.relativeDay("2026-10-11", today: "2026-10-10"), "tomorrow")
        XCTAssertEqual(GoalsCopy.relativeDay("2026-10-08", today: "2026-10-10"), "2 days ago")
    }

    /// US daylight saving ends on Nov 1 2026: a local calendar counts the 25-hour day short.
    func testRelativeDayAcrossDaylightSavingEnd() {
        let saved = NSTimeZone.default
        NSTimeZone.default = TimeZone(identifier: "America/New_York")!
        defer { NSTimeZone.default = saved }
        XCTAssertEqual(GoalsCopy.relativeDay("2026-11-02", today: "2026-10-31"), "in 2 days")
        XCTAssertEqual(GoalsCopy.relativeDay("2026-11-01", today: "2026-10-31"), "tomorrow")
        XCTAssertEqual(GoalsCopy.relativeDay("2026-10-31", today: "2026-11-02"), "2 days ago")
    }

    func testShortTitleDropsParenthetical() {
        XCTAssertEqual(GoalsCopy.shortTitle("Nightly stretch (knee hugs, figure-4 twists, open books)"), "Nightly stretch")
        XCTAssertEqual(GoalsCopy.shortTitle("Finish the NYC Marathon, uninjured"), "Finish the NYC Marathon, uninjured")
    }

    func testCheckTitleAndCountdown() throws {
        XCTAssertEqual(GoalDetailCopy.checkTitle("Foot today: better, same, or worse?"), "Foot today")
        let home = try PrepDecoding.decode(GoalsHome.self, from: Data(GoalsModelsTests.homeSample.utf8))
        XCTAssertEqual(GoalHeroCopy.countdown(home.goals[0]), "22 days · Sun Nov 1")
    }

    /// Skips are budgeted per commitment, so each row says its own, never a sum across rows.
    func testPipsShowEachCommitmentsOwnSkipsLeft() throws {
        let home = try PrepDecoding.decode(GoalsHome.self, from: Data(GoalsModelsTests.homeSample.utf8))
        let rows = home.goals[0].week.commitments
        let stretch = GoalPips(rows[0], name: GoalsCopy.shortName(rows[0].action))
        XCTAssertEqual(stretch.spoken, "Stretch: 0 of 6 days, 1 skip left")
        XCTAssertEqual(stretch.states, Array(repeating: "missed", count: 6) + ["ahead"], "six to do, then the skip left dashed")
        XCTAssertEqual(stretch.count, "0 of 6")
        let run = GoalPips(rows[1], name: GoalsCopy.shortName(rows[1].action))
        XCTAssertEqual(run.spoken, "Run: 0 of 1 day", "a row with no skip budget says nothing of skips")
        XCTAssertEqual(run.states, ["missed"])
    }

    func testPipsFillDoneAndMinThenSpentAndLeftSkips() throws {
        let row = try PrepDecoding.decode(GoalCommitmentProgress.self, from: Data(
            #"{"id":"s","action":"Nightly stretch (knees)","target":6,"done":2,"min":1,"skips":2,"skipped":1}"#.utf8))
        let pips = GoalPips(row, name: "Stretch")
        XCTAssertEqual(pips.states, ["done", "done", "done", "missed", "missed", "missed", "skip", "ahead"])
        XCTAssertEqual(pips.spoken, "Stretch: 3 of 6 days, 1 skip left")
        var spent = row
        spent.skipped = 2
        XCTAssertEqual(GoalPips(spent, name: "Stretch").spoken, "Stretch: 3 of 6 days, 0 skips left")
    }

    /// A day row from a server that sends `week_days` is the Brief's week as days, Mon–Sun, with
    /// today and yesterday following the row's own check-ins so a tap shows before the reply.
    func testDayRowIsTheWeekAsDaysWithLiveTodayAndYesterday() throws {
        let json = #"""
        {"id":"s","action":"Nightly stretch","target":6,"done":3,"min":0,"skips":1,"skipped":0,"week_days":[
          {"date":"2026-10-26","state":"done"},{"date":"2026-10-27","state":"done"},{"date":"2026-10-28","state":"done"},
          {"date":"2026-10-29","state":"missed"},{"date":"2026-10-30","state":"ask"},{"date":"2026-10-31","state":"today"},
          {"date":"2026-11-01","state":"ahead"}]}
        """#
        var row = try PrepDecoding.decode(GoalCommitmentProgress.self, from: Data(json.utf8))
        XCTAssertEqual(row.weekDays.count, 7)
        let pips = GoalPips(row, name: "Stretch", today: "2026-10-31")
        XCTAssertEqual(pips.states, ["done", "done", "done", "missed", "ask", "today", "ahead"])
        XCTAssertEqual(pips.count, "3 of 6 · 1 skip left")
        XCTAssertEqual(pips.spoken, "Stretch: 3 of 6 days, 1 skip left")
        row.yesterday = .skip
        row.today = .done
        XCTAssertEqual(GoalPips(row, name: "Stretch", today: "2026-10-31").states,
                       ["done", "done", "done", "missed", "skip", "done", "ahead"], "an optimistic tap shows at once")
        row.today = nil
        XCTAssertEqual(GoalPips(row, name: "Stretch", today: "2026-10-31").states[5], "today", "a cleared tap too")
        XCTAssertEqual(GoalPips(row, name: "Stretch").states[5], "today", "without today it draws the server's week")
    }

    func testWidgetDaysFollowTheRowsCheckMark() {
        var item = AtlasWidgetGoals.Item(slug: "g", commitment: "s", action: "Stretch", weekCount: 3, target: 6,
                                         isDone: false, days: ["done", "missed", "today", "ahead", "ahead", "ahead", "ahead"],
                                         todayIndex: 2)
        XCTAssertEqual(item.liveDays?[2], "today")
        item.isDone = true
        XCTAssertEqual(item.liveDays?[2], "done", "a widget tap fills today's dot before the server answers")
        item.days = nil
        XCTAssertNil(item.liveDays, "an older snapshot falls back to count pips")
    }

    func testItemPipsCountPastTheTarget() throws {
        let row = try PrepDecoding.decode(GoalCommitmentProgress.self, from: Data(
            #"{"id":"o","action":"Outreach","target":3,"done":4,"unit":"item"}"#.utf8))
        let pips = GoalPips(row, name: "Outreach")
        XCTAssertEqual(pips.states, ["done", "done", "done", "done"])
        XCTAssertEqual(pips.spoken, "Outreach: 4 of 3 this week")
    }

    func testMissTwiceSaysYesterdayAndShowsEveryFlaggedRow() throws {
        var goal = try PrepDecoding.decode(GoalsHome.self, from: Data(GoalsModelsTests.homeSample.utf8)).goals[0]
        goal.flags.missTwice = goal.week.commitments.map(\.id)
        let rows = GoalDetailCopy.missTwiceRows(goal)
        XCTAssertEqual(rows.map(\.id), goal.week.commitments.map(\.id), "every flagged commitment, not only the first")
        XCTAssertEqual(GoalDetailCopy.missTwice(rows[0]), "Missed stretch yesterday. Even the 2-min version counts.")
        let item = try PrepDecoding.decode(GoalCommitmentProgress.self, from: Data(
            #"{"id":"o","action":"Outreach","target":5,"unit":"item"}"#.utf8))
        XCTAssertEqual(GoalDetailCopy.missTwice(item), "Short on outreach two weeks running. One today counts.")
        XCTAssertEqual(GoalPips.atRiskLabel(rows[0]), "Don't miss twice")
        XCTAssertEqual(GoalPips.atRiskLabel(item), "Short 2 weeks running")
    }

    /// On the detail screen the flag is said once: the hero's chip, then only what to do on the Today row.
    func testMissTwiceActionOnlyOnFlaggedRowsToday() throws {
        var goal = try PrepDecoding.decode(GoalsHome.self, from: Data(GoalsModelsTests.homeSample.utf8)).goals[0]
        let stretch = goal.week.commitments[0], run = goal.week.commitments[1]
        goal.flags.missTwice = [stretch.id]
        XCTAssertEqual(GoalDetailCopy.missTwiceAction(stretch, in: goal, day: .today),
                       "Missed yesterday. Even the 2-min version counts.")
        XCTAssertNil(GoalDetailCopy.missTwiceAction(run, in: goal, day: .today), "an unflagged row says nothing")
        XCTAssertNil(GoalDetailCopy.missTwiceAction(stretch, in: goal, day: .yesterday))
        let item = try PrepDecoding.decode(GoalCommitmentProgress.self, from: Data(
            #"{"id":"o","action":"Outreach","target":5,"unit":"item"}"#.utf8))
        goal.flags.missTwice = ["o"]
        let line = try XCTUnwrap(GoalDetailCopy.missTwiceAction(item, in: goal, day: .today))
        XCTAssertEqual(line, "One today counts.")
        XCTAssertFalse(line.contains("two weeks"), "the chip already says short two weeks running")
    }

    func testWatchForLeadsTodayAndPlanKeepsTheRest() throws {
        XCTAssertEqual(GoalDetailCopy.watchFor("Late bedtime  "), "Watch for: Late bedtime")
        XCTAssertNil(GoalDetailCopy.watchFor(" \n"))
        XCTAssertTrue(GoalDetailCopy.hasPlan(try detail()), "objective and done-when stay in Plan")
        var json = try JSONSerialization.jsonObject(with: Data(GoalsModelsTests.detailJSON().utf8)) as! [String: Any]
        json["objective"] = ""
        json["done_when"] = []
        json["obstacle"] = "Late bedtime"
        let onlyObstacle = try PrepDecoding.decode(GoalDetail.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertFalse(GoalDetailCopy.hasPlan(onlyObstacle), "no empty Plan once the obstacle moved up")
    }

    func testSourceErrorsLine() {
        XCTAssertNil(GoalDetailCopy.sourceErrors([]))
        XCTAssertEqual(GoalDetailCopy.sourceErrors(["prep.days: attempts file not found"]),
                       "Couldn't count Prep: attempts file not found")
        XCTAssertEqual(GoalDetailCopy.sourceErrors(["foo.bar: unknown source"]),
                       "Couldn't count foo.bar: unknown source")
        XCTAssertEqual(GoalDetailCopy.sourceErrors(["prep.days: down", "garmin.sleep: no file"]),
                       "Couldn't count Prep: down\nCouldn't count garmin.sleep: no file")
    }

    func testSkipDisabledWhenBudgetSpentUnlessAlreadySkipped() throws {
        var row = try PrepDecoding.decode(GoalCommitmentProgress.self, from: Data(#"{"id":"x","skips":1,"skipped":1}"#.utf8))
        XCTAssertTrue(GoalDetailCopy.skipDisabled(row, selected: nil))
        XCTAssertFalse(GoalDetailCopy.skipDisabled(row, selected: .skip))
        row.skipped = 0
        XCTAssertFalse(GoalDetailCopy.skipDisabled(row, selected: nil))
    }
}
