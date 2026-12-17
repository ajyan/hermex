import XCTest
@testable import HermesMobile

private final class FakeBodyClient: BodyDataClient, @unchecked Sendable {
    private let lock = NSLock()
    private var _log: [String] = []

    var homeResults: [Result<BodyHome, Error>] = []
    /// Per-call gates for `home()`: call n waits on `homeGates[n]` when set, after signaling `homeStarted`.
    var homeGates: [Int: AsyncStream<Void>] = [:]
    var homeStarted: AsyncStream<Int>.Continuation?
    var decideResults: [Result<BodyProposal, Error>] = []

    var log: [String] { lock.withLock { _log } }

    func home() async throws -> BodyHome {
        let (call, result): (Int, Result<BodyHome, Error>) = lock.withLock {
            _log.append("home")
            let call = _log.filter { $0 == "home" }.count - 1
            guard !homeResults.isEmpty else { return (call, .failure(URLError(.badServerResponse))) }
            return (call, homeResults.count > 1 ? homeResults.removeFirst() : homeResults[0])
        }
        homeStarted?.yield(call)
        if let gate = homeGates[call] { for await _ in gate { break } }
        return try result.get()
    }

    func decide(proposalID: String, accept: Bool) async throws -> BodyProposal {
        try lock.withLock {
            _log.append("decide:\(proposalID):\(accept ? "accept" : "skip")")
            guard !decideResults.isEmpty else { throw URLError(.badServerResponse) }
            return try decideResults.removeFirst().get()
        }
    }

    func prescription(day: String?) async throws -> BodyPrescription { throw URLError(.unsupportedURL) }
    func save(_ session: BodySession) async throws -> BodySession { throw URLError(.unsupportedURL) }
    func finish(id: String, check: BodyCheck) async throws -> BodyFinishResult { throw URLError(.unsupportedURL) }
    /// What `session(id:)` answers, by id; an id with none throws.
    var sessionsByID: [String: BodySession] = [:]
    private(set) var sessionReads = 0
    /// When set, `session(id:)` signals `sessionStarted` and waits on it before answering.
    var sessionGate: AsyncStream<Void>?
    var sessionStarted: AsyncStream<Void>.Continuation?

    func session(id: String) async throws -> BodySession {
        lock.withLock { sessionReads += 1 }
        sessionStarted?.yield()
        if let sessionGate { for await _ in sessionGate { break } }
        guard let session = sessionsByID[id] else { throw URLError(.unsupportedURL) }
        return session
    }

    func sessions(before: String?) async throws -> [BodySessionSummary] { throw URLError(.unsupportedURL) }
    func lift(id: String) async throws -> BodyLift { throw URLError(.unsupportedURL) }
    func plan() async throws -> BodyPlan { throw URLError(.unsupportedURL) }
    func savePlan(_ plan: BodyPlan) async throws -> BodyPlan { throw URLError(.unsupportedURL) }
    func sleepHistory() async throws -> SleepHistory? { throw URLError(.unsupportedURL) }
    func pickCue(lift: String, index: Int) async throws -> BodyForm { throw URLError(.unsupportedURL) }

    var activityResults: [Result<BodyHome, Error>] = []

    func logActivity(kind: String, minutes: Int) async throws -> BodyHome {
        try lock.withLock {
            _log.append("log:\(kind):\(minutes)")
            guard !activityResults.isEmpty else { throw URLError(.badServerResponse) }
            return try activityResults.removeFirst().get()
        }
    }

    func removeActivity(id: String) async throws -> BodyHome {
        try lock.withLock {
            _log.append("remove:\(id)")
            guard !activityResults.isEmpty else { throw URLError(.badServerResponse) }
            return try activityResults.removeFirst().get()
        }
    }
}

@MainActor
final class BodyHomeViewModelTests: XCTestCase {
    private func home(proposals: Int = 2) throws -> BodyHome {
        let base = try PrepDecoding.decode(BodyHome.self, from: BodyModelsTests.fixture("home.json"))
        return base.with(proposals: (1...max(proposals, 1)).prefix(proposals).map { proposal("p\($0)") })
    }

    private func proposal(_ id: String) -> BodyProposal {
        let json = #"{"id":"\#(id)","kind":"reset","lift":"strict-press","title":"Reset \#(id)","why":["a"],"rule":"r","status":"pending"}"#
        return try! PrepDecoding.decode(BodyProposal.self, from: Data(json.utf8))
    }

    private func loaded(_ vm: BodyHomeViewModel) -> BodyHome? {
        if case .loaded(let home) = vm.state { return home }
        return nil
    }

    func testLoadsHome() async throws {
        let client = FakeBodyClient()
        client.homeResults = [.success(try home())]
        let vm = BodyHomeViewModel(client: client)
        XCTAssertEqual(vm.state, .loading)
        await vm.load()
        let loaded = try XCTUnwrap(loaded(vm))
        XCTAssertEqual(loaded.phaseLabel, "Build · 6 weeks to January")
        XCTAssertEqual(loaded.next?.day, "push")
        XCTAssertEqual(loaded.proposals.map(\.id), ["p1", "p2"])
    }

    func testHulchersCardShowsTheNewestWorkoutsNote() async throws {
        let client = FakeBodyClient()
        let home = try home()
        let newest = try XCTUnwrap(home.sessions.first)
        client.homeResults = [.success(home)]
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        XCTAssertNil(vm.latestNote, "a session whose read fails leaves the card without a note")
        XCTAssertEqual(BodyHomeCopy.hulcherKicker(vm.latestNote), "Hulcher")

        // The note is written a little after the workout: the next load reads the session again.
        let json = #"{"id":"\#(newest.id)","day":"\#(newest.day)","exercises":[],"coach_note":{"headline":"Good work","body":["Keep the weight."]}}"#
        client.sessionsByID[newest.id] = try PrepDecoding.decode(BodySession.self, from: Data(json.utf8))
        await vm.load()
        XCTAssertEqual(vm.latestNote?.note.headline, "Good work")
        XCTAssertTrue(BodyHomeCopy.hulcherKicker(vm.latestNote).hasPrefix("Hulcher · after \(newest.label), "))

        await vm.load()
        XCTAssertEqual(client.sessionReads, 2, "a note already in hand isn't read again")
    }

    func testHulchersCardWaitsForTheNoteReadBeforeSayingThereIsNone() async throws {
        let client = FakeBodyClient()
        let home = try home()
        let newest = try XCTUnwrap(home.sessions.first)
        client.homeResults = [.success(home)]
        let json = #"{"id":"\#(newest.id)","day":"\#(newest.day)","exercises":[],"coach_note":{"headline":"Good work","body":["Keep the weight."]}}"#
        client.sessionsByID[newest.id] = try PrepDecoding.decode(BodySession.self, from: Data(json.utf8))
        let (gate, release) = AsyncStream<Void>.makeStream()
        let (started, signal) = AsyncStream<Void>.makeStream()
        client.sessionGate = gate
        client.sessionStarted = signal
        let vm = BodyHomeViewModel(client: client)
        XCTAssertFalse(vm.noteLoaded)

        let load = Task { await vm.load() }
        for await _ in started { break }
        XCTAssertNotNil(loaded(vm), "home shows before the note's read answers")
        XCTAssertFalse(vm.noteLoaded, "the card stands in for the note while it is read")
        XCTAssertNil(vm.latestNote)

        release.yield()
        await load.value
        XCTAssertTrue(vm.noteLoaded)
        XCTAssertEqual(vm.latestNote?.note.headline, "Good work")
    }

    func testAFailedNoteReadOrNoWorkoutsStillEndsTheWait() async throws {
        let client = FakeBodyClient()
        client.homeResults = [.success(try home())]
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        XCTAssertTrue(vm.noteLoaded, "a failed read says there's no note rather than waiting forever")
        XCTAssertNil(vm.latestNote)

        let empty = BodyHome(phase: "build", phaseLabel: "", starts: nil, next: nil, week: try home().week, sleep: nil,
                             lifts: [], sessions: [], proposals: [], gaps: [])
        let noWorkouts = FakeBodyClient()
        noWorkouts.homeResults = [.success(empty)]
        let fresh = BodyHomeViewModel(client: noWorkouts)
        await fresh.load()
        XCTAssertTrue(fresh.noteLoaded)
        XCTAssertEqual(noWorkouts.sessionReads, 0)
    }

    func testNotFoundIsUnavailable() async {
        let client = FakeBodyClient()
        client.homeResults = [.failure(APIError.http(statusCode: 404, body: nil))]
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        XCTAssertEqual(vm.state, .unavailable)
    }

    // MARK: Try again, and opening from the last good home

    func testTryAgainShowsThePlaceholderWhileItReads() async throws {
        let client = FakeBodyClient()
        client.homeResults = [.failure(URLError(.notConnectedToInternet)), .success(try home())]
        let (gate, release) = AsyncStream<Void>.makeStream()
        let (started, startedContinuation) = AsyncStream<Int>.makeStream()
        client.homeGates = [1: gate]
        client.homeStarted = startedContinuation
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        guard case .failed = vm.state else { return XCTFail("expected failed") }

        let retry = Task { await vm.load() }
        for await call in started where call == 1 { break }
        XCTAssertEqual(vm.state, .loading, "Try again goes back to the placeholder, not a still failure")
        release.yield()
        await retry.value
        XCTAssertNotNil(loaded(vm))
    }

    func testAKeptHomeOpensDrawnAndRefreshesInPlace() async throws {
        let cache = ModuleHomeCache().slot(for: URL(string: "https://home.example.com")!)
        let first = try home()
        let newest = try XCTUnwrap(first.sessions.first)
        let opener = FakeBodyClient()
        opener.homeResults = [.success(first)]
        let json = #"{"id":"\#(newest.id)","day":"\#(newest.day)","exercises":[],"coach_note":{"headline":"Good work","body":["Keep the weight."]}}"#
        opener.sessionsByID[newest.id] = try PrepDecoding.decode(BodySession.self, from: Data(json.utf8))
        let earlier = BodyHomeViewModel(client: opener, cache: cache)
        XCTAssertEqual(earlier.state, .loading, "nothing kept yet: a true first load")
        await earlier.load()

        // The next open starts on the kept home and note, before any read.
        let client = FakeBodyClient()
        let fresh = BodyHome(phase: first.phase, phaseLabel: "Fresh", starts: first.starts, next: first.next,
                             week: first.week, sleep: first.sleep, lifts: first.lifts, sessions: first.sessions,
                             proposals: [], gaps: first.gaps)
        client.homeResults = [.success(fresh)]
        let (gate, release) = AsyncStream<Void>.makeStream()
        let (started, startedContinuation) = AsyncStream<Int>.makeStream()
        client.homeGates = [0: gate]
        client.homeStarted = startedContinuation
        let vm = BodyHomeViewModel(client: client, cache: cache)
        XCTAssertEqual(vm.state, .loaded(first))
        XCTAssertEqual(vm.latestNote?.note.headline, "Good work")
        XCTAssertTrue(vm.noteLoaded)

        // The refresh lands under it: the placeholder never shows.
        let refresh = Task { await vm.load() }
        for await call in started where call == 0 { break }
        XCTAssertEqual(vm.state, .loaded(first))
        release.yield()
        await refresh.value
        XCTAssertEqual(loaded(vm)?.phaseLabel, "Fresh")
        XCTAssertEqual(client.sessionReads, 0, "the kept note is for the same workout, so it isn't read again")
    }

    func testAFailedRefreshOverAKeptHomeSaysSo() async throws {
        let cache = ModuleHomeCache().slot(for: URL(string: "https://home.example.com")!)
        let kept = try home()
        cache.save(kept)
        let client = FakeBodyClient()
        client.homeResults = [.failure(URLError(.notConnectedToInternet)), .success(kept)]
        let vm = BodyHomeViewModel(client: client, cache: cache)
        XCTAssertFalse(vm.refreshFailed, "nothing has failed before the first read")

        await vm.load()
        XCTAssertEqual(vm.state, .loaded(kept), "the kept home stays on screen")
        XCTAssertTrue(vm.refreshFailed, "and says it is not fresh")

        await vm.load()
        XCTAssertFalse(vm.refreshFailed, "an answer clears it")
    }

    func testAHomeKeptForOneServerNeverOpensUnderAnother() async throws {
        let caches = ModuleHomeCache()
        let client = FakeBodyClient()
        client.homeResults = [.success(try home())]
        await BodyHomeViewModel(client: client, cache: caches.slot(for: URL(string: "https://home.example.com")!)).load()

        let other = BodyHomeViewModel(client: FakeBodyClient(),
                                      cache: caches.slot(for: URL(string: "https://work.example.com")!))
        XCTAssertEqual(other.state, .loading)
        XCTAssertNil(other.latestNote)

        let same = BodyHomeViewModel(client: FakeBodyClient(),
                                     cache: caches.slot(for: URL(string: "https://home.example.com")!))
        XCTAssertNotNil(loaded(same))
    }

    func testAServerThatStopsServingBodyDropsItsKeptHome() async throws {
        let cache = ModuleHomeCache().slot(for: URL(string: "https://home.example.com")!)
        let client = FakeBodyClient()
        client.homeResults = [.success(try home()), .failure(APIError.http(statusCode: 404, body: nil))]
        let vm = BodyHomeViewModel(client: client, cache: cache)
        await vm.load()
        await vm.load()
        XCTAssertEqual(vm.state, .unavailable)
        XCTAssertEqual(BodyHomeViewModel(client: FakeBodyClient(), cache: cache).state, .loading)
    }

    func testADecidedProposalIsNotOfferedAgainOnTheNextOpen() async throws {
        let cache = ModuleHomeCache().slot(for: URL(string: "https://home.example.com")!)
        let client = FakeBodyClient()
        client.homeResults = [.success(try home())]
        client.decideResults = [.success(proposal("p1")), .failure(URLError(.notConnectedToInternet))]
        let vm = BodyHomeViewModel(client: client, cache: cache)
        await vm.load()
        let proposals = try XCTUnwrap(loaded(vm)?.proposals)
        await vm.decide(proposals[0], accept: false)
        await vm.decide(proposals[1], accept: false)

        let next = BodyHomeViewModel(client: FakeBodyClient(), cache: cache)
        XCTAssertEqual(loaded(next)?.proposals.map(\.id), ["p2"], "the skipped one is gone; the one the server refused is kept")
    }

    func testFirstLoadFailureShowsTheError() async {
        let client = FakeBodyClient()
        client.homeResults = [.failure(URLError(.notConnectedToInternet))]
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        guard case .failed = vm.state else { return XCTFail("expected failed, got \(vm.state)") }
    }

    func testRefreshFailureKeepsContent() async throws {
        let client = FakeBodyClient()
        let first = try home()
        client.homeResults = [.success(first), .failure(URLError(.timedOut))]
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        await vm.load()
        XCTAssertEqual(vm.state, .loaded(first))
    }

    func testRefreshNotFoundDropsContent() async throws {
        let client = FakeBodyClient()
        client.homeResults = [.success(try home()), .failure(APIError.http(statusCode: 404, body: nil))]
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        await vm.load()
        XCTAssertEqual(vm.state, .unavailable)
    }

    func testDecideSkipRemovesProposalAndKeepsTheRest() async throws {
        let client = FakeBodyClient()
        client.homeResults = [.success(try home())]
        client.decideResults = [.success(proposal("p1"))]
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        await vm.decide(try XCTUnwrap(loaded(vm)?.proposals.first), accept: false)
        XCTAssertEqual(loaded(vm)?.proposals.map(\.id), ["p2"])
        XCTAssertEqual(client.log, ["home", "decide:p1:skip"])
        XCTAssertNil(vm.decideError)
    }

    func testAcceptReloadsHome() async throws {
        let client = FakeBodyClient()
        client.homeResults = [.success(try home()), .success(try home(proposals: 1))]
        client.decideResults = [.success(proposal("p1"))]
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        await vm.decide(try XCTUnwrap(loaded(vm)?.proposals.first), accept: true)
        XCTAssertEqual(client.log, ["home", "decide:p1:accept", "home"])
        XCTAssertEqual(loaded(vm)?.proposals.map(\.id), ["p1"])
    }

    func testStaleLoadDoesNotOverwriteNewerOne() async throws {
        let client = FakeBodyClient()
        let stale = try home()
        let fresh = BodyHome(
            phase: "build", phaseLabel: "Fresh", starts: nil, next: nil, week: stale.week, sleep: nil,
            lifts: [], sessions: [], proposals: [], gaps: [])
        client.homeResults = [.success(stale), .success(fresh)]
        let (gate, release) = AsyncStream<Void>.makeStream()
        let (started, startedContinuation) = AsyncStream<Int>.makeStream()
        client.homeGates = [0: gate]
        client.homeStarted = startedContinuation
        let vm = BodyHomeViewModel(client: client)
        let slow = Task { await vm.load() }
        for await call in started where call == 0 { break }
        await vm.load()
        release.yield()
        await slow.value
        XCTAssertEqual(loaded(vm)?.phaseLabel, "Fresh")
    }

    func testCancelledDecideStillRollsBack() async throws {
        let client = FakeBodyClient()
        client.homeResults = [.success(try home())]
        client.decideResults = [.failure(CancellationError())]
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        await vm.decide(try XCTUnwrap(loaded(vm)?.proposals.first), accept: false)
        XCTAssertEqual(loaded(vm)?.proposals.map(\.id), ["p1", "p2"])
        XCTAssertNil(vm.decideError)
    }

    func testDecidingAnAlreadyDecidedProposalKeepsItHidden() async throws {
        for status in [404, 409] {
            let client = FakeBodyClient()
            client.homeResults = [.success(try home())]
            client.decideResults = [.failure(APIError.http(statusCode: status, body: nil))]
            let vm = BodyHomeViewModel(client: client)
            await vm.load()
            await vm.decide(try XCTUnwrap(loaded(vm)?.proposals.first), accept: true)
            XCTAssertEqual(loaded(vm)?.proposals.map(\.id), ["p2"], "\(status): already decided, so it stays gone")
            XCTAssertNil(vm.decideError, "\(status)")
            XCTAssertTrue(vm.deciding.isEmpty)
        }
    }

    func testDecideRollsBackOnFailure() async throws {
        let client = FakeBodyClient()
        client.homeResults = [.success(try home(proposals: 3))]
        client.decideResults = [.failure(URLError(.notConnectedToInternet))]
        let vm = BodyHomeViewModel(client: client)
        await vm.load()
        await vm.decide(try XCTUnwrap(loaded(vm)?.proposals[1]), accept: true)
        XCTAssertEqual(loaded(vm)?.proposals.map(\.id), ["p1", "p2", "p3"])
        XCTAssertNotNil(vm.decideError)
        XCTAssertTrue(vm.deciding.isEmpty)
    }
}

final class BodyHomeCopyTests: XCTestCase {
    func testSleepTitleReadsHoursAndMinutes() {
        XCTAssertEqual(BodyHomeCopy.sleepTitle(hours: 7.2), "Last night · 7h 12m")
        XCTAssertEqual(BodyHomeCopy.sleepTitle(hours: 5.05), "Last night · 5h 03m")
        XCTAssertEqual(BodyHomeCopy.sleepTitle(hours: nil), "Last night")
    }

    func testSleepDetailLeavesOutMissingPieces() throws {
        let full = try PrepDecoding.decode(BodyHomeSleep.self, from: Data(
            #"{"hours":7.2,"quality":4,"bed":"2026-11-29T22:48","wake":"2026-11-30T06:05"}"#.utf8))
        XCTAssertEqual(BodyHomeCopy.sleepDetail(full), "Rated 4 · 10:48 → 6:05")
        let bare = try PrepDecoding.decode(BodyHomeSleep.self, from: Data(#"{"hours":6}"#.utf8))
        XCTAssertNil(BodyHomeCopy.sleepDetail(bare))
    }

    func testSessionDateAndSubtitle() throws {
        XCTAssertEqual(BodyHomeCopy.sessionDate("not a date"), "not a date")
        let session = try PrepDecoding.decode(BodySessionSummary.self, from: Data(
            #"{"id":"a","day":"pull","label":"Pull","date":"2026-11-28","minutes":46,"trimmed":true}"#.utf8))
        XCTAssertTrue(BodyHomeCopy.sessionSubtitle(session).hasSuffix("46 min · one set dropped"))
        // Logged all at once: no "0 min".
        let instant = try PrepDecoding.decode(BodySessionSummary.self, from: Data(
            #"{"id":"b","day":"pull","label":"Pull","date":"2026-11-13","minutes":0,"auto_finished":true}"#.utf8))
        XCTAssertEqual(BodyHomeCopy.sessionSubtitle(instant),
                       "\(BodyHomeCopy.sessionDate("2026-11-13")) · saved itself")
        XCTAssertEqual(BodyHomeCopy.doneToday([instant], today: "2026-11-13"), "Pull done")
    }

    func testAPastWorkoutsTitleAndChips() throws {
        XCTAssertEqual(BodySessionCopy.title(id: "2026-11-09-pull"), "Pull")
        XCTAssertEqual(BodySessionCopy.title(id: "x"), "Workout")
        XCTAssertEqual(BodySessionCopy.checkChips(BodyCheck(effort: .grinder, back: .fine, shoulders: .pain, pain: BodyPain(score: 4, lift: "x"))),
                       ["Grinder", "Lower back fine", "Shoulder blades pain", "Pain 4 of 10"])
        XCTAssertEqual(BodyAskHulcher.draft(aboutSession: "Pull", date: "Mon, Nov 9"), "Hulcher, about Pull on Mon, Nov 9: ")
    }

    func testDoneDaysReadAsWeekdayNames() {
        XCTAssertEqual(BodyHomeCopy.doneDays([.done, .off, .done, .today, .ahead, .ahead, .ahead]), "Monday and Wednesday")
        XCTAssertEqual(BodyHomeCopy.doneDays([.ahead, .ahead, .ahead, .ahead, .ahead, .done, .ahead]), "Saturday")
        XCTAssertEqual(BodyHomeCopy.doneDays([.today, .ahead]), "none yet this week")
    }

    func testLiftedLabelsFollowTheWeek() throws {
        let home = try PrepDecoding.decode(BodyHome.self, from: BodyModelsTests.fixture("home.json"))
        let week = home.week
        let sessions = try ["pull", "push"].enumerated().map { offset, label in
            try PrepDecoding.decode(BodySessionSummary.self, from: Data(
                #"{"id":"\#(label)","day":"\#(label)","label":"\#(label.capitalized)","date":"\#(week.days[offset == 0 ? 2 : 0])"}"#.utf8))
        }
        XCTAssertEqual(BodyHomeCopy.liftedLabels(week: week, sessions: sessions), "Push, Pull")
        XCTAssertNil(BodyHomeCopy.liftedLabels(week: week, sessions: []))
    }

    private func lift(_ json: String) throws -> BodyHomeLift {
        try PrepDecoding.decode(BodyHomeLift.self, from: Data(json.utf8))
    }

    func testUpFromLabelAndLiftSummary() throws {
        let incline = try lift(#"{"id":"i","name":"Incline bench","weight_label":"150 lb","up":true,"up_from":145,"dots":[true,true,true,false]}"#)
        XCTAssertEqual(incline.upFromLabel, "145 lb")
        XCTAssertEqual(BodyHomeCopy.liftSummary(incline),
                       "Incline bench, 150 lb, up from 145 lb. Last time 3 of 4 sets hit the top of the range")
        let db = try lift(#"{"id":"d","name":"DB bench","weight_label":"42.5s","up":true,"up_from":40,"dots":[]}"#)
        XCTAssertEqual(db.upFromLabel, "40s")
        XCTAssertEqual(BodyHomeCopy.liftSummary(db), "DB bench, 42.5s, up from 40s")
        let noFrom = try lift(#"{"id":"x","name":"X","weight_label":"50 lb","up":true}"#)
        XCTAssertNil(noFrom.upFromLabel)
        XCTAssertEqual(BodyHomeCopy.liftSummary(noFrom), "X, 50 lb, going up")
        let pull = try lift(#"{"id":"p","name":"Pull-ups","weight_label":"BW","up":false,"dots":[true,false,false,false],"goal_reps":[8,7,6,6]}"#)
        XCTAssertEqual(BodyHomeCopy.liftSummary(pull), "Pull-ups, BW. Last time 1 of 4 sets at goal")
    }

    func testLiftsGroupUnderTheirDay() throws {
        let lifts = try [("i", "push"), ("s", "legs"), ("p", "push"), ("x", "")].map { id, day in
            try lift(#"{"id":"\#(id)","name":"\#(id)","day":"\#(day)","weight_label":"BW"}"#)
        }
        let groups = BodyHomeCopy.liftGroups(lifts)
        XCTAssertEqual(groups.map(\.title), ["Push", "Legs", "Other"], "days in the server's order")
        XCTAssertEqual(groups.map { $0.lifts.map(\.id) }, [["i", "p"], ["s"], ["x"]])
    }

    func testLiftsGroupUnderTheirBodyPart() throws {
        let lifts = try [("row", "pull", "back"), ("press", "push", "shoulders"), ("bench", "push", "chest"),
                         ("pulldown", "pull", "back"), ("carry", "pull", "")].map { id, day, muscle in
            try lift(#"{"id":"\#(id)","name":"\#(id)","day":"\#(day)","muscle":"\#(muscle)","weight_label":"BW"}"#)
        }
        let groups = BodyHomeCopy.liftGroups(lifts)
        XCTAssertEqual(groups.map(\.title), ["Chest", "Shoulders", "Back", "Pull"],
                       "body parts in their fixed order, then an untagged lift under its day")
        XCTAssertEqual(groups.map { $0.lifts.map(\.id) }, [["bench"], ["press"], ["row", "pulldown"], ["carry"]])
    }

    func testSavingThePlanKeepsALiftsBodyPart() throws {
        let json = #"{"id":"db-row","name":"Row","muscle":"back","section":"main","sets":3,"reps":[10,10],"load":{"unit":"lb"}}"#
        let exercise = try PrepDecoding.decode(BodyPlanExercise.self, from: Data(json.utf8))
        let saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(exercise)) as? [String: Any]
        XCTAssertEqual(saved?["muscle"] as? String, "back")
    }

    func testGoalLabelAndOtherDays() {
        XCTAssertEqual(BodyHomeCopy.goalLabel([8, 7, 6, 6]), "Goal 8·7·6·6")
        XCTAssertEqual(BodyHomeCopy.otherDays(than: "legs"), ["push", "pull"])
    }

    func testOtherDaysLeaveOutWhatWasFinishedToday() throws {
        func summary(_ day: String, _ date: String) throws -> BodySessionSummary {
            try PrepDecoding.decode(BodySessionSummary.self, from: Data(
                #"{"id":"\#(date)-\#(day)","day":"\#(day)","label":"\#(day.capitalized)","date":"\#(date)"}"#.utf8))
        }
        // Push finished this morning, so Legs is next; Pull was yesterday and can still be done today.
        let sessions = [try summary("push", "2026-11-30"), try summary("pull", "2026-11-29")]
        XCTAssertEqual(BodyHomeCopy.otherDays(than: "legs", sessions: sessions, today: "2026-11-30"), ["pull"])
        XCTAssertEqual(BodyHomeCopy.otherDays(than: "legs", sessions: sessions, today: "2026-12-01"), ["push", "pull"])
        XCTAssertEqual(BodyHomeCopy.doneToday(sessions, today: "2026-11-30"), "Push done")
        XCTAssertNil(BodyHomeCopy.doneToday(sessions, today: "2026-12-02"))
        // With nothing up next (Recover week), every day not finished today can still be lifted.
        XCTAssertEqual(BodyHomeCopy.otherDays(than: "", sessions: sessions, today: "2026-11-30"), ["legs", "pull"])
        let both = sessions + [try summary("pull", "2026-11-30")]
        XCTAssertEqual(BodyHomeCopy.otherDays(than: "legs", sessions: both, today: "2026-11-30"), [])
    }

    func testLocalDayIsTheCalendarDay() throws {
        let date = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 23, minute: 50)))
        XCTAssertEqual(BodyHomeCopy.localDay(date), "2026-03-07")
    }

    func testDayStatesMapToDeckDots() {
        // A past day without a workout wears the deck's "off" mark, as on the deck's Lifted row; never "missed".
        XCTAssertEqual(
            [BodyDayState.done, .off, .today, .ahead, .unknown].map(\.deckDotState),
            ["done", "off", "today", "ahead", "off"])
    }

    func testMinutesReadInHoursFromAnHour() {
        XCTAssertNil(BodyHomeCopy.minutes(nil))
        XCTAssertNil(BodyHomeCopy.minutes(0))
        XCTAssertEqual(BodyHomeCopy.minutes(59), "59 min")
        XCTAssertEqual(BodyHomeCopy.minutes(60), "1 h")
        XCTAssertEqual(BodyHomeCopy.minutes(78), "1 h 18 min")
    }

    func testAnActivityRowNamesItsLengthDistanceAndSource() throws {
        let run = try activity(#"{"id":"garmin-1","kind":"run","label":"Run","date":"2026-11-21","minutes":58,"distance_label":"4.6 mi","source":"Garmin"}"#)
        XCTAssertEqual(BodyHomeCopy.activitySubtitle(run), "\(BodyHomeCopy.sessionDate("2026-11-21")) · 58 min · 4.6 mi · Garmin")
        let yoga = try activity(#"{"id":"garmin-2","kind":"yoga","label":"Yoga","date":"2026-11-21","source":"Garmin"}"#)
        XCTAssertEqual(BodyHomeCopy.activitySubtitle(yoga), "\(BodyHomeCopy.sessionDate("2026-11-21")) · Garmin")
        let lift = try activity(#"{"id":"2026-11-18-pull","kind":"lift","label":"Pull","date":"2026-11-18","minutes":20,"trimmed":true,"auto_finished":true}"#)
        XCTAssertEqual(BodyHomeCopy.activitySubtitle(lift),
                       "\(BodyHomeCopy.sessionDate("2026-11-18")) · 20 min · one set dropped · saved itself")
    }

    func testActivePipsFillTowardTheGoalThenCountPastIt() throws {
        func pips(_ minutes: Int) throws -> [Int] {
            let count = BodyHomeCopy.activePips(try active(minutes))
            return [count.filled, count.total, count.extra]
        }
        XCTAssertEqual(try pips(0), [0, 10, 0])
        XCTAssertEqual(try pips(116), [7, 10, 0], "a part pip is not filled")
        XCTAssertEqual(try pips(150), [10, 10, 0])
        XCTAssertEqual(try pips(225), [10, 10, 5])
        XCTAssertEqual(try pips(900), [10, 10, 10], "past twice the goal draws no more")
        XCTAssertEqual(BodyHomeCopy.activeValue(try active(116)), "116 of 150. Runs count double.")
        XCTAssertEqual(BodyHomeCopy.activeValue(try active(225)), "225, past the 150 goal. Runs count double.")
        let wide = try PrepDecoding.decode(BodyActiveMinutes.self, from: Data(#"{"minutes":0,"goal":300,"pip":10}"#.utf8))
        XCTAssertEqual(BodyHomeCopy.activePips(wide).total, 12, "the row never outgrows its card")
        let odd = try PrepDecoding.decode(BodyActiveMinutes.self, from: Data(#"{"minutes":40,"goal":0,"pip":0}"#.utf8))
        let count = BodyHomeCopy.activePips(odd)
        XCTAssertEqual([count.filled, count.total, count.extra], [1, 1, 1], "a zero pip or goal never divides by zero")
    }

    private func activity(_ json: String) throws -> BodyActivity {
        try PrepDecoding.decode(BodyActivity.self, from: Data(json.utf8))
    }

    private func active(_ minutes: Int) throws -> BodyActiveMinutes {
        try PrepDecoding.decode(BodyActiveMinutes.self, from: Data(#"{"minutes":\#(minutes),"goal":150,"pip":15}"#.utf8))
    }

    func testWeekValueReadsTheSubtitleToo() {
        XCTAssertEqual(BodyHomeCopy.weekValue([.done, .off, .done, .today], subtitle: "Push, Legs"),
                       "Monday and Wednesday. Push, Legs")
        XCTAssertEqual(BodyHomeCopy.weekValue([.today], subtitle: nil), "none yet this week")
    }
}

/// Logging yoga by hand and taking it back, on Body home.
@MainActor
final class BodyActivityLogTests: XCTestCase {
    private func home(phaseLabel: String? = nil) throws -> BodyHome {
        let base = try PrepDecoding.decode(BodyHome.self, from: BodyModelsTests.fixture("home.json"))
        guard let phaseLabel else { return base }
        return BodyHome(phase: base.phase, phaseLabel: phaseLabel, starts: nil, next: nil, week: base.week, sleep: nil,
                        lifts: [], sessions: [], logKinds: ["yoga"], proposals: [], gaps: [])
    }

    private func loaded(_ model: BodyHomeViewModel) -> BodyHome? {
        if case .loaded(let home) = model.state { return home }
        return nil
    }

    private func activity(_ json: String) throws -> BodyActivity {
        try PrepDecoding.decode(BodyActivity.self, from: Data(json.utf8))
    }

    func testLoggingYogaShowsTheHomeTheServerAnswersWithAndAFailureKeepsWhatWasThere() async throws {
        let client = FakeBodyClient()
        let before = try home()
        let after = try home(phaseLabel: "After")
        client.homeResults = [.success(before)]
        let model = BodyHomeViewModel(client: client)
        await model.load()

        client.activityResults = [.failure(URLError(.timedOut))]
        await model.logYoga(minutes: 25)
        XCTAssertEqual(model.activityError, "Couldn't save that. Try again.")
        XCTAssertEqual(loaded(model)?.phaseLabel, before.phaseLabel, "nothing shows as logged")
        XCTAssertEqual(model.landedLogs, 0)
        XCTAssertFalse(model.changingActivity)

        client.activityResults = [.success(after)]
        await model.logYoga(minutes: 25)
        XCTAssertNil(model.activityError)
        XCTAssertEqual(loaded(model)?.phaseLabel, "After")
        XCTAssertEqual(model.landedLogs, 1, "the haptic plays once the server has it")
        XCTAssertEqual(client.log.filter { $0.hasPrefix("log:") }, ["log:yoga:25", "log:yoga:25"])
    }

    func testOnlyWhatHeLoggedCanBeRemoved() async throws {
        let client = FakeBodyClient()
        client.homeResults = [.success(try home())]
        let model = BodyHomeViewModel(client: client)
        await model.load()
        let garmin = try activity(#"{"id":"garmin-1","kind":"yoga","label":"Yoga","date":"2026-11-21","source":"Garmin"}"#)
        await model.remove(garmin)
        XCTAssertFalse(client.log.contains { $0.hasPrefix("remove:") })

        let logged = try activity(#"{"id":"yoga-2026-11-21-ab12","kind":"yoga","label":"Yoga","date":"2026-11-21","minutes":25,"removable":true}"#)
        XCTAssertEqual(BodyHomeCopy.activitySubtitle(logged), "\(BodyHomeCopy.sessionDate("2026-11-21")) · 25 min")
        client.activityResults = [.success(try home(phaseLabel: "No yoga"))]
        await model.remove(logged)
        XCTAssertEqual(client.log.last, "remove:yoga-2026-11-21-ab12")
        XCTAssertEqual(model.landedLogs, 0, "a removal is not a success to celebrate")
        XCTAssertEqual(loaded(model)?.phaseLabel, "No yoga")
    }
}
