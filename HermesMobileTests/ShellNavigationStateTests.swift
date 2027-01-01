import XCTest
@testable import HermesMobile

final class ShellNavigationStateTests: XCTestCase {
    func testLaunchRootIsNewChatAndDrawerClosed() {
        let state = ShellNavigationState()

        guard case .newChat = state.root else { return XCTFail("launch root should be a new chat") }
        XCTAssertTrue(state.path.isEmpty)
        XCTAssertFalse(state.isDrawerOpen)
        XCTAssertTrue(state.isCreatingNewChat)
        XCTAssertNil(state.selectedSessionID)
    }

    func testSelectingSessionClearsPathAndClosesDrawer() {
        var state = ShellNavigationState()
        state.push(.tasks)
        state.isDrawerOpen = true
        let revision = state.rootRevision

        state.select(SessionSummary(sessionId: "s1"))

        XCTAssertEqual(state.root, .session(SessionSummary(sessionId: "s1")))
        XCTAssertTrue(state.path.isEmpty)
        XCTAssertFalse(state.isDrawerOpen)
        XCTAssertEqual(state.selectedSessionID, "s1")
        XCTAssertEqual(state.rootRevision, revision + 1)
    }

    func testPushClosesDrawer() {
        var state = ShellNavigationState()
        state.isDrawerOpen = true

        state.push(.projects)

        XCTAssertEqual(state.path, [.projects])
        XCTAssertFalse(state.isDrawerOpen)
    }

    // The drawer is home: a screen it opened returns to it, and nothing else does.

    func testAScreenTheDrawerOpenedReturnsToTheDrawer() {
        var state = ShellNavigationState()
        state.isDrawerOpen = true

        state.pushFromDrawer(.dailyDeck)

        XCTAssertEqual(state.path, [.dailyDeck])
        XCTAssertFalse(state.isDrawerOpen)
        XCTAssertTrue(state.returnsToDrawer)
        XCTAssertTrue(state.coversChat)

        // Back empties the path; the chat stays covered until the drawer has reopened.
        state.path = []
        XCTAssertTrue(state.coversChat)
        state.isDrawerOpen = true
        state.clearDrawerReturn()
        XCTAssertFalse(state.returnsToDrawer)
        XCTAssertTrue(state.coversChat)
    }

    // One surface moves at a time: the drawer closes, then its row's screen pushes.

    func testADrawerRowClosesTheDrawerBeforeItsScreenPushes() {
        var state = ShellNavigationState()
        state.isDrawerOpen = true

        state.beginDrawerPush(.goals)

        // The drawer is closing and nothing has pushed; the chat under it stays covered.
        XCTAssertFalse(state.isDrawerOpen)
        XCTAssertTrue(state.path.isEmpty)
        XCTAssertEqual(state.pendingDrawerPush, .goals)
        XCTAssertTrue(state.coversChat)

        state.finishDrawerPush()

        XCTAssertEqual(state.path, [.goals])
        XCTAssertNil(state.pendingDrawerPush)
        XCTAssertTrue(state.returnsToDrawer)
        XCTAssertTrue(state.coversChat)

        // A second completion (a retargeted animation) pushes nothing more.
        state.finishDrawerPush()
        XCTAssertEqual(state.path, [.goals])
    }

    func testADrawerRowPushesAtOnceWhenTheDrawerIsAlreadyClosed() {
        var state = ShellNavigationState()

        state.beginDrawerPush(.settings(nil))

        XCTAssertEqual(state.path, [.settings(nil)])
        XCTAssertNil(state.pendingDrawerPush)
        XCTAssertTrue(state.returnsToDrawer)
    }

    func testReopeningTheDrawerTakesBackTheWaitingScreen() {
        var state = ShellNavigationState()
        state.isDrawerOpen = true
        state.beginDrawerPush(.goals)

        state.isDrawerOpen = true
        state.finishDrawerPush()

        XCTAssertTrue(state.path.isEmpty)
        XCTAssertTrue(state.isDrawerOpen)
        XCTAssertFalse(state.returnsToDrawer)
    }

    func testAnotherChatOrScreenTakesBackTheWaitingScreen() {
        var picked = ShellNavigationState()
        picked.isDrawerOpen = true
        picked.beginDrawerPush(.goals)
        picked.select(SessionSummary(sessionId: "s1"))
        picked.finishDrawerPush()
        XCTAssertTrue(picked.path.isEmpty)
        XCTAssertFalse(picked.coversChat)

        var linked = ShellNavigationState()
        linked.isDrawerOpen = true
        linked.beginDrawerPush(.goals)
        linked.showOnly(.dailyDeck)
        linked.finishDrawerPush()
        XCTAssertEqual(linked.path, [.dailyDeck])
        XCTAssertFalse(linked.returnsToDrawer)
    }

    /// A deep link or a route can write the path directly while the drawer is still closing.
    /// The drawer row's screen must not then land on top of it.
    func testAScreenArrivingWhileTheDrawerClosesTakesBackTheWaitingScreen() {
        var state = ShellNavigationState()
        state.isDrawerOpen = true
        state.beginDrawerPush(.goals)
        XCTAssertEqual(state.pendingDrawerPush, .goals)

        state.path.append(.tasks)
        XCTAssertNil(state.pendingDrawerPush)
        state.finishDrawerPush()
        XCTAssertEqual(state.path, [.tasks], "the row's screen is not stacked on the one that arrived")

        // The same for a path set whole, as a route does.
        state = ShellNavigationState()
        state.isDrawerOpen = true
        state.beginDrawerPush(.goals)
        state.path = [.meals]
        state.finishDrawerPush()
        XCTAssertEqual(state.path, [.meals])
    }

    func testAChatPickedInTheDrawerSwapsUnderItAndLeavesTheDrawerToClose() {
        var state = ShellNavigationState()
        state.isDrawerOpen = true
        let revision = state.rootRevision

        let closes = state.changeRootUnderDrawer { $0.select(SessionSummary(sessionId: "s1")) }

        XCTAssertTrue(closes)
        XCTAssertEqual(state.selectedSessionID, "s1")
        XCTAssertEqual(state.rootRevision, revision + 1)
        XCTAssertTrue(state.isDrawerOpen)
        XCTAssertTrue(state.coversChat)

        // With the drawer closed there is nothing to close: the chat just swaps.
        var closed = ShellNavigationState()
        closed.push(.tasks)
        XCTAssertFalse(closed.changeRootUnderDrawer { $0.select(SessionSummary(sessionId: "s2")) })
        XCTAssertFalse(closed.isDrawerOpen)
        XCTAssertTrue(closed.path.isEmpty)
    }

    func testAScreenPushedOverItStillReturnsToTheDrawer() {
        var state = ShellNavigationState()
        state.pushFromDrawer(.brain)
        state.push(.goals)

        XCTAssertTrue(state.returnsToDrawer)
    }

    func testAScreenOpenedFromAChatDoesNotReturnToTheDrawer() {
        var state = ShellNavigationState()
        state.push(.dailyDeck)
        XCTAssertFalse(state.returnsToDrawer)

        // A drawer return left over from an earlier visit never leaks into a later push.
        state.path = []
        state.pushFromDrawer(.brain)
        state.path = []
        state.push(.goals)
        XCTAssertFalse(state.returnsToDrawer)
    }

    func testADeepLinkOrANewRootForgetsTheDrawerReturn() {
        var state = ShellNavigationState()
        state.pushFromDrawer(.brain)
        XCTAssertTrue(state.returnsToDrawer)
        state.showOnly(.dailyDeck)
        XCTAssertFalse(state.returnsToDrawer)

        var other = ShellNavigationState()
        other.pushFromDrawer(.brain)
        XCTAssertTrue(other.returnsToDrawer)
        other.select(SessionSummary(sessionId: "s1"))
        XCTAssertFalse(other.returnsToDrawer)
        XCTAssertFalse(other.coversChat)
    }

    func testAChatOpenedFromARunOffersTheRunBack() {
        var state = ShellNavigationState()
        let run: [ShellPushDestination] = [.brain, .brainRoute(.prep(.home)), .brainRoute(.prep(.run))]
        state.path = run
        state.select(PendingNewChatRoute(initialDraft: "Go deeper"), returningTo: state.path)
        XCTAssertTrue(state.path.isEmpty, "the chat is on screen")
        XCTAssertEqual(state.returnPath, run)
        state.returnToSavedScreens()
        XCTAssertEqual(state.path, run, "Back to Prep puts the run on top of the chat again")
        XCTAssertTrue(state.returnPath.isEmpty)
    }

    func testAnotherChatForgetsTheRun() {
        var state = ShellNavigationState()
        state.select(PendingNewChatRoute(), returningTo: [.brainRoute(.prep(.run))])
        state.select(PendingNewChatRoute())
        XCTAssertTrue(state.returnPath.isEmpty)
    }

    func testBrainHomePopsBackToTheHomeInThePath() {
        var state = ShellNavigationState()
        state.path = [.brain, .brainRoute(.module(.wiki)), .brainRoute(.page(.wiki, "wiki/a.md"))]

        state.showBrainHome()

        XCTAssertEqual(state.path, [.brain])
    }

    func testBrainHomeReplacesAPageOpenedFromChat() {
        var state = ShellNavigationState()
        state.path = [.brainRoute(.page(.wiki, "wiki/a.md")), .brainRoute(.page(.people, "crm/sam.md"))]

        state.showBrainHome()

        XCTAssertEqual(state.path, [.brain])
    }

    func testBrainHomeKeepsTheScreenThePageWasOpenedFrom() {
        var state = ShellNavigationState()
        state.path = [.dailyDeck, .brainRoute(.page(.journal, "journal/2026-10-01.md"))]

        state.showBrainHome()

        XCTAssertEqual(state.path, [.dailyDeck, .brain])
    }

    func testBrainHomeUsesTheNearestHomeAfterAChatLink() {
        var state = ShellNavigationState()
        state.path = [.brainRoute(.page(.wiki, "wiki/a.md")), .brain, .brainRoute(.module(.people))]
        state.isDrawerOpen = true

        state.showBrainHome()

        XCTAssertEqual(state.path, [.brainRoute(.page(.wiki, "wiki/a.md")), .brain])
        XCTAssertFalse(state.isDrawerOpen)
    }

    func testRememberedNewChatReportsCreatedSession() {
        var state = ShellNavigationState()
        let route = PendingNewChatRoute()
        state.select(route)

        state.remember(SessionSummary(sessionId: "c1"))

        XCTAssertEqual(state.root, .newChat(route))
        XCTAssertEqual(state.selectedSessionID, "c1")
        XCTAssertFalse(state.isCreatingNewChat)
    }

    func testNewChatIsEmptyUntilItsFirstTurn() {
        var state = ShellNavigationState()
        XCTAssertTrue(state.isOnEmptyNewChat)

        state.remember(SessionSummary(sessionId: "c1"))
        XCTAssertTrue(state.isOnEmptyNewChat)

        state.markNewChatStarted()
        XCTAssertFalse(state.isOnEmptyNewChat)

        state.select(PendingNewChatRoute())
        XCTAssertTrue(state.isOnEmptyNewChat)
    }

    func testSessionRootIsNeverAnEmptyNewChat() {
        var state = ShellNavigationState()
        state.select(SessionSummary(sessionId: "s1"))
        XCTAssertFalse(state.isOnEmptyNewChat)
        state.markNewChatStarted()
        XCTAssertFalse(state.isOnEmptyNewChat)
    }

    func testSelectingNewChatForgetsRememberedSession() {
        var state = ShellNavigationState()
        state.remember(SessionSummary(sessionId: "c1"))

        state.select(PendingNewChatRoute())

        XCTAssertNil(state.selectedSessionID)
        XCTAssertTrue(state.isCreatingNewChat)
    }

    func testRemovingCurrentSessionResetsRootToNewChat() {
        var sessionState = ShellNavigationState()
        sessionState.select(SessionSummary(sessionId: "s1"))
        sessionState.remove(sessionID: "s1")
        guard case .newChat = sessionState.root else { return XCTFail("removed session root should become a new chat") }

        var newChatState = ShellNavigationState()
        let route = PendingNewChatRoute()
        newChatState.select(route)
        newChatState.remember(SessionSummary(sessionId: "c1"))
        newChatState.remove(sessionID: " c1 ")
        guard case .newChat(let replacement) = newChatState.root else { return XCTFail("expected new chat") }
        XCTAssertNotEqual(replacement.id, route.id)
        XCTAssertNil(newChatState.selectedSessionID)
    }

    func testRemovingCurrentSessionKeepsTheDrawerAsItWas() {
        var state = ShellNavigationState()
        state.select(SessionSummary(sessionId: "s1"))
        state.isDrawerOpen = true

        state.remove(sessionID: "s1")

        XCTAssertTrue(state.isDrawerOpen, "archiving from the drawer must not close it")
    }

    func testRemovingAnotherSessionKeepsRoot() {
        var state = ShellNavigationState()
        state.select(SessionSummary(sessionId: "s1"))

        state.remove(sessionID: "other")

        XCTAssertEqual(state.root, .session(SessionSummary(sessionId: "s1")))
    }

    func testCloseWorkoutPopsBackToBodyHome() {
        var state = ShellNavigationState()
        state.push(.body)
        state.push(.bodyWorkout("push"))
        state.closeWorkout()
        XCTAssertEqual(state.path, [.body], "Done on the finish screen lands on Body home")

        state.closeWorkout()
        XCTAssertEqual(state.path, [.body], "with no workout open it changes nothing")
    }

    func testCloseWorkoutPopsAReopenedWorkoutBackToItsPage() {
        var state = ShellNavigationState()
        state.push(.body)
        state.push(.bodySession("2026-11-16-push"))
        state.push(.bodyReopen("2026-11-16-push"))
        state.closeWorkout()
        XCTAssertEqual(state.path, [.body, .bodySession("2026-11-16-push")],
                       "Done on a reopened workout lands on the past workout's page")
    }

    func testShowOnlyReplacesPath() {
        var state = ShellNavigationState()
        state.push(.projects)
        state.push(.project("p"))
        state.isDrawerOpen = true

        state.showOnly(.settings(.notifications))

        XCTAssertEqual(state.path, [.settings(.notifications)])
        XCTAssertFalse(state.isDrawerOpen)
    }

    func testOpeningDrawerRequestsRefresh() {
        XCTAssertTrue(ShellNavigationState.drawerOpenRequestsRefresh(wasOpen: false, isOpen: true))
        XCTAssertFalse(ShellNavigationState.drawerOpenRequestsRefresh(wasOpen: true, isOpen: true))
        XCTAssertFalse(ShellNavigationState.drawerOpenRequestsRefresh(wasOpen: true, isOpen: false))
        XCTAssertFalse(ShellNavigationState.drawerOpenRequestsRefresh(wasOpen: false, isOpen: false))
    }

    func testDeepLinkLoadIsSingleFlightAndIgnoresBlankIDs() {
        var state = ShellNavigationState()

        XCTAssertNil(state.beginDeepLinkedSessionLoad(id: "   "))
        XCTAssertEqual(state.beginDeepLinkedSessionLoad(id: " d1 "), "d1")
        XCTAssertNil(state.beginDeepLinkedSessionLoad(id: "d2"))

        state.finishDeepLinkedSessionLoad(id: "d1")

        XCTAssertEqual(state.beginDeepLinkedSessionLoad(id: "d2"), "d2")
    }

    func testOnlyScreensACardOrChipOpensZoomFromTheirSource() {
        XCTAssertTrue(ShellPushDestination.goal("marathon").zoomsFromSource)
        XCTAssertTrue(ShellPushDestination.brainRoute(.page(.wiki, "prompt-caching")).zoomsFromSource)
        XCTAssertTrue(ShellPushDestination.brainRoute(.prep(.home)).zoomsFromSource)
        for run in [PrepRoute.run, .testout("u1"), .bonus, .story("s9")] {
            XCTAssertFalse(ShellPushDestination.brainRoute(.prep(run)).zoomsFromSource,
                           "\(run) has an unsent answer, so it never zooms (a zoom screen can be pulled down to dismiss)")
        }
        for drawerScreen: ShellPushDestination in [.projects, .tasks, .kanban, .dailyDeck, .brain, .goals, .money, .feedback, .settings(nil)] {
            XCTAssertFalse(drawerScreen.zoomsFromSource, "\(drawerScreen) slides in from the drawer")
        }
    }

    func testABrainCitationZoomsIntoThePageItLinks() {
        let citation = BrainCitation.citations(in: "See [Prompt caching](brain://wiki/prompt-caching).").first
        XCTAssertEqual(citation?.destination, .brainRoute(.page(.wiki, "prompt-caching")))
    }

    // MARK: - The book

    func testAPlainLaunchOpensTheBook() {
        let state = ShellNavigationState.opening(isLaunch: true, somethingPending: false, opensOnBook: true)
        XCTAssertTrue(state.isBookOpen)
        XCTAssertFalse(state.isDrawerOpen)
        XCTAssertTrue(state.coversChat, "the chat under the book must not take the keyboard")
    }

    func testALaunchWithSomethingPendingGoesStraightToIt() {
        for opensOnBook in [true, false] {
            let state = ShellNavigationState.opening(isLaunch: true, somethingPending: true, opensOnBook: opensOnBook)
            XCTAssertFalse(state.isBookOpen)
            XCTAssertFalse(state.isDrawerOpen)
        }
    }

    func testTheMenuOpensWhenTheBookIsOffOrTheServerChanged() {
        for (isLaunch, opensOnBook) in [(true, false), (false, true), (false, false)] {
            let state = ShellNavigationState.opening(isLaunch: isLaunch, somethingPending: false, opensOnBook: opensOnBook)
            XCTAssertFalse(state.isBookOpen)
            XCTAssertTrue(state.isDrawerOpen)
        }
    }

    func testOnlyTheFirstServerShownIsALaunch() {
        let bots = URL(string: "https://bots.example.test")!, web = URL(string: "https://web.example.test")!

        var fresh = ShellLaunch()
        fresh.showed(.unconfigured)
        XCTAssertTrue(fresh.isLaunch(on: web), "signing in for the first time")
        fresh.showed(.loggedIn(server: web))
        XCTAssertFalse(fresh.isLaunch(on: web))

        var signedOut = ShellLaunch()
        signedOut.showed(.loggedOut(server: web))
        XCTAssertTrue(signedOut.isLaunch(on: web), "signing back in to the same server")

        // The app launched on a Hermes server, signed in or not, and he switches to a webui one.
        for state in [AuthManager.State.loggedIn(server: bots), .loggedOut(server: bots)] {
            var switched = ShellLaunch()
            switched.showed(state)
            XCTAssertFalse(switched.isLaunch(on: web))
            switched.showed(.loggedIn(server: web))
            XCTAssertFalse(switched.isLaunch(on: bots))
        }
    }

    func testClosingTheMenuReturnsToTheBook() {
        var state = onTheBook()
        state.isDrawerOpen = true
        XCTAssertTrue(state.showsBook)
        state.isDrawerOpen = false
        XCTAssertTrue(state.isBookOpen)
    }

    func testAScreenOpenedFromTheMenuClosesTheBookAndReturnsToTheMenu() {
        var state = onTheBook()
        state.isDrawerOpen = true
        state.beginDrawerPush(.goals)
        XCTAssertTrue(state.isBookOpen, "the drawer closes over the book, not the chat")

        state.finishDrawerPush()
        XCTAssertFalse(state.isBookOpen)
        XCTAssertTrue(state.showsBook, "drawn until the screen covers it")
        XCTAssertTrue(state.returnsToDrawer)

        state.rootWasCovered()
        XCTAssertFalse(state.showsBook)
        state.path = []
        XCTAssertTrue(state.returnsToDrawer)
    }

    func testAScreenBackedOutOfMidSlideLeavesNoBookBehind() {
        var state = onTheBook()
        state.pushFromDrawer(.goals)
        state.path = []
        XCTAssertFalse(state.showsBook)
    }

    func testOpenTodayComesBackToTheBook() {
        var state = onTheBook()
        state.push(.dailyDeck)
        XCTAssertFalse(state.returnsToDrawer)
        state.path = []
        XCTAssertTrue(state.isBookOpen)
    }

    func testTheMenuOpensTheBookOnItsFirstPage() {
        var state = ShellNavigationState()
        state.isDrawerOpen = true
        let revision = state.bookRevision
        XCTAssertTrue(state.changeRootUnderDrawer { $0.openBook() }, "the drawer is still to be closed over it")
        XCTAssertTrue(state.isBookOpen)
        XCTAssertEqual(state.bookRevision, revision + 1)
        XCTAssertTrue(state.isOnBareNewChat, "the chat under the book is untouched")
    }

    func testLinksStillReachTheirTargetsOverTheBook() {
        var chat = onTheBook()
        chat.select(SessionSummary(sessionId: "s1"))
        XCTAssertFalse(chat.showsBook)
        XCTAssertEqual(chat.selectedSessionID, "s1")

        var newChat = onTheBook()
        newChat.select(PendingNewChatRoute(autoStartsVoiceInput: true))
        XCTAssertFalse(newChat.showsBook)
        XCTAssertFalse(newChat.coversChat)

        var screen = onTheBook()
        screen.showOnly(.meals)
        XCTAssertEqual(screen.path, [.meals])
    }

    func testNewChatLeavesTheBook() {
        var state = onTheBook()
        state.closeBook()
        XCTAssertFalse(state.coversChat)
    }

    func testDeletingTheChatUnderTheBookKeepsTheBook() {
        var state = ShellNavigationState()
        state.select(SessionSummary(sessionId: "s1"))
        state.openBook()
        state.isDrawerOpen = true
        state.remove(sessionID: "s1")
        XCTAssertTrue(state.isBookOpen)
        XCTAssertTrue(state.isDrawerOpen)
    }

    func testOnlyTheMenuAndTheBookAreHome() {
        var state = onTheBook()
        XCTAssertTrue(state.isAtHome)
        state.push(.dailyDeck)
        XCTAssertFalse(state.isAtHome)

        state = ShellNavigationState()
        XCTAssertFalse(state.isAtHome, "in a chat")
        state.isDrawerOpen = true
        XCTAssertTrue(state.isAtHome)
    }

    func testOnlyTheFirstReturnOfADayIsNew() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        func at(_ day: Int, _ hour: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2030, month: 2, day: day, hour: hour)))
        }
        var gate = BookDayGate(enteredAt: try at(1, 7), calendar: calendar)
        XCTAssertFalse(gate.isFirstReturn(at: try at(1, 23)))
        XCTAssertTrue(gate.isFirstReturn(at: try at(2, 6)))
        XCTAssertFalse(gate.isFirstReturn(at: try at(2, 7)))
    }

    /// The first launch after an update opens as it did before, unless he had turned the book on.
    func testTheAppOpensOnTheBookOnlyForOneWhoChoseIt() throws {
        let suite = "book-settings-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let home = URL(string: "https://one.example.test")!, settings = BookSettings(defaults: defaults)
        func launch() -> ShellNavigationState {
            .opening(isLaunch: true, somethingPending: false, opensOnBook: settings.opensOnBook(for: home))
        }
        XCTAssertFalse(launch().isBookOpen, "never asked")
        XCTAssertTrue(launch().isDrawerOpen)
        settings.choose(false, for: home)
        XCTAssertFalse(launch().isBookOpen, "turned off")
        XCTAssertTrue(launch().isDrawerOpen)
        settings.choose(true, for: home)
        XCTAssertTrue(launch().isBookOpen, "turned on")
    }

    func testTheBookSwitchIsPerServerAndOffUntilChosen() throws {
        let suite = "book-settings-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let one = URL(string: "https://one.example.test")!, two = URL(string: "https://two.example.test")!
        let settings = BookSettings(defaults: defaults)
        XCTAssertFalse(settings.opensOnBook(for: one))

        defaults.set(true, forKey: BookSettings.opensOnBookKey(for: one))
        XCTAssertTrue(settings.opensOnBook(for: one))
        XCTAssertFalse(settings.opensOnBook(for: two))

        settings.remove(for: one)
        XCTAssertFalse(settings.opensOnBook(for: one))
    }

    private func onTheBook() -> ShellNavigationState {
        .opening(isLaunch: true, somethingPending: false, opensOnBook: true)
    }

    // MARK: - Covered chat stream

    @MainActor
    func testAChatThatComesBackKeepsItsStream() {
        let covered = CoveredChatStream()
        var suspended = 0
        covered.hold { suspended += 1 }
        covered.release()
        covered.suspendHeld()
        XCTAssertEqual(suspended, 0)
    }

    @MainActor
    func testAHeldChatThatGoesAwaySuspendsOnce() {
        let covered = CoveredChatStream()
        var suspended = 0
        covered.hold { suspended += 1 }
        covered.suspendHeld()
        covered.suspendHeld()
        XCTAssertEqual(suspended, 1)
    }
}
