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
