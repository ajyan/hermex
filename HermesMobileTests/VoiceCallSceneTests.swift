import XCTest
@testable import HermesMobile

final class VoiceCallSceneTests: XCTestCase {
    private let journal = VoiceCallSources.source(path: "journal/2026/10-October/2026-10-22.md")!
    private let wiki = VoiceCallSources.source(path: "wiki/running/taper-plan.md")!

    // MARK: Phase from the call's state

    func testBasePhaseFollowsTheCall() {
        func base(_ state: VoiceCallState, heard: Bool = true, sources: Int = 0) -> VoiceCallScenePhase {
            .base(state: state, heardUser: heard, sourceCount: sources)
        }
        XCTAssertEqual(base(.connecting, heard: false), .idle)
        XCTAssertEqual(base(.listening, heard: false), .idle)
        XCTAssertEqual(base(.listening), .listen)
        XCTAssertEqual(base(.thinking), .think)
        XCTAssertEqual(base(.thinking, sources: 2), .tools)
        XCTAssertEqual(base(.speaking, sources: 2), .speak)
        XCTAssertEqual(base(.awaitingApproval("rm"), sources: 2), .think)
        XCTAssertEqual(base(.reconnecting), .idle)
        XCTAssertEqual(base(.ended(nil)), .idle)
    }

    func testACallIsConnectedOncePastConnectingAndUntilItEnds() {
        // An opening turn takes the call from connecting straight to thinking.
        for state in [VoiceCallState.listening, .thinking, .speaking, .awaitingApproval("rm"), .reconnecting] {
            XCTAssertTrue(state.isConnected, "\(state)")
        }
        for state in [VoiceCallState.idle, .connecting, .ended(nil), .ended("Lost connection")] {
            XCTAssertFalse(state.isConnected, "\(state)")
        }
    }

    func testOnlyAHangUpOrACleanEndOfAConnectedCallIsNotAnError() {
        func isError(connected: Bool, failed: Bool = false, hungUp: Bool = false) -> Bool {
            VoiceCallEndFeedback.isError(everConnected: connected, failed: failed, userHungUp: hungUp)
        }
        XCTAssertFalse(isError(connected: true, hungUp: true))
        XCTAssertFalse(isError(connected: true), "The system's call controls ended a live call")
        XCTAssertTrue(isError(connected: true, failed: true), "A dropped call")
        XCTAssertTrue(isError(connected: false), "A start that failed without saying why")
        XCTAssertTrue(isError(connected: false, failed: true))
        XCTAssertFalse(isError(connected: false, hungUp: true), "Cancelling while it connects is a hang-up")
        XCTAssertTrue(isError(connected: true, failed: true, hungUp: true))
    }

    func testReplyLandsFirstAndACutOffWins() {
        func resolved(_ base: VoiceCallScenePhase, now: TimeInterval) -> VoiceCallScenePhase {
            .resolved(base: base, now: now, convergeUntil: 10, interruptUntil: 5)
        }
        XCTAssertEqual(resolved(.speak, now: 4), .interrupt)
        XCTAssertEqual(resolved(.speak, now: 9.9), .converge)
        XCTAssertEqual(resolved(.speak, now: 10), .speak)
        XCTAssertEqual(resolved(.listen, now: 9), .listen)
        XCTAssertEqual(resolved(.listen, now: 4.9), .interrupt)
    }

    // MARK: Tracking a turn

    func testFirstWordsWakeTheField() {
        var tracker = VoiceCallSceneTracker()
        tracker.heard("")
        XCTAssertFalse(tracker.heardUser)
        tracker.heard("When did")
        XCTAssertTrue(tracker.heardUser)
    }

    func testMemoriesResetWhenATurnIsSentAndGrowOnlyWhileStreaming() {
        var tracker = VoiceCallSceneTracker()
        tracker.stateChanged(from: .listening, to: .thinking)
        XCTAssertTrue(tracker.heardUser)
        tracker.absorb([journal], isStreaming: false)
        XCTAssertTrue(tracker.sources.isEmpty)
        tracker.absorb([journal], isStreaming: true)
        tracker.absorb([wiki, journal], isStreaming: true)
        XCTAssertEqual(tracker.sources, [journal, wiki])

        // An approval mid-turn keeps them.
        tracker.stateChanged(from: .thinking, to: .awaitingApproval("ok?"))
        tracker.stateChanged(from: .awaitingApproval("ok?"), to: .thinking)
        XCTAssertEqual(tracker.sources.count, 2)

        tracker.stateChanged(from: .thinking, to: .speaking)
        XCTAssertEqual(tracker.replyStarts, 1)
        XCTAssertEqual(tracker.foundAnnouncement, "Found 2 notes")

        // The run ends; the reply's memories stay until the next turn goes out.
        tracker.absorb([], isStreaming: false)
        tracker.stateChanged(from: .speaking, to: .listening)
        XCTAssertEqual(tracker.sources.count, 2)
        tracker.stateChanged(from: .listening, to: .thinking)
        XCTAssertTrue(tracker.sources.isEmpty)
        XCTAssertNil(tracker.foundAnnouncement)
    }

    func testAReplyWithOneMemoryAnnouncesItSingular() {
        var tracker = VoiceCallSceneTracker()
        tracker.stateChanged(from: .listening, to: .thinking)
        tracker.absorb([wiki], isStreaming: true)
        tracker.stateChanged(from: .thinking, to: .speaking)
        XCTAssertEqual(tracker.foundAnnouncement, "Found 1 note")
    }

    // MARK: Layout

    func testScatterKeepsItsGapForEverySeed() {
        for seed in UInt64(0)..<60 {
            var rng = StarfieldRandom(seed: seed)
            for (count, gap) in [(4, 0.62), (6, 0.5), (6, 0.95)] {
                let points = ConstellationLayout.scatter(count: count, rMin: 0.45, rMax: 1, minGap: gap, using: &rng)
                XCTAssertEqual(points.count, count)
                for i in points.indices {
                    let radius = (points[i].x * points[i].x + points[i].y * points[i].y).squareRoot()
                    XCTAssertLessThanOrEqual(radius, 1.000_001)
                    XCTAssertGreaterThanOrEqual(radius, 0.449_999)
                    for j in points.indices where j > i {
                        let d = points[i] - points[j]
                        XCTAssertGreaterThanOrEqual((d.x * d.x + d.y * d.y).squareRoot(), gap - 1e-9, "seed \(seed)")
                    }
                }
            }
        }
    }

    func testEachTurnDrawsADifferentConstellation() {
        var first = StarfieldRandom(seed: 1), second = StarfieldRandom(seed: 2), replay = StarfieldRandom(seed: 1)
        let a = ConstellationLayout.turn(using: &first)
        let b = ConstellationLayout.turn(using: &second)
        let c = ConstellationLayout.turn(using: &replay)
        XCTAssertNotEqual(a.slots, b.slots)
        XCTAssertEqual(a.slots, c.slots)
        XCTAssertEqual(a.slots.count, VoiceCallSources.cap)
        // The shape keeps the layout's arrangement, pulled in, flipped to y-up, at a bounded depth.
        for (slot, knot) in zip(a.slots, a.shape) {
            XCTAssertEqual(knot.x, slot.x * 0.68, accuracy: 1e-9)
            XCTAssertEqual(knot.y, -slot.y * 0.68, accuracy: 1e-9)
            XCTAssertLessThanOrEqual(abs(knot.z), 0.45)
        }
    }

    func testAMemoryUsedAgainLightsInItsOwnSlot() {
        let memory: [(id: String, usedAt: Double)?] = [("journal", 1), ("wiki", 2), nil, nil, nil, nil]
        XCTAssertEqual(ConstellationLayout.slot(for: "wiki", memory: memory, taken: []), 1)
        // A new memory takes a slot no memory has used, never one lit this turn.
        XCTAssertEqual(ConstellationLayout.slot(for: "person", memory: memory, taken: [2]), 3)
    }

    func testANewMemoryTakesTheSlotUsedLongestAgoOnceAllAreUsed() {
        let memory: [(id: String, usedAt: Double)?] = [("a", 5), ("b", 1), ("c", 3), ("d", 4), ("e", 6), ("f", 7)]
        XCTAssertEqual(ConstellationLayout.slot(for: "new", memory: memory, taken: []), 1)
        XCTAssertEqual(ConstellationLayout.slot(for: "new", memory: memory, taken: [1]), 2)
        // Its own slot, lit this turn by something else, isn't taken from it.
        XCTAssertEqual(ConstellationLayout.slot(for: "a", memory: memory, taken: [0]), 1)
    }

    func testNoiseIsSmoothAndInRange() {
        for step in 0..<200 {
            let x = Double(step) * 0.037
            let value = StarNoise.value(x, 1.3, -2.7)
            XCTAssertGreaterThanOrEqual(value, 0)
            XCTAssertLessThan(value, 1)
            XCTAssertLessThan(abs(StarNoise.value(x + 0.001, 1.3, -2.7) - value), 0.01)
        }
    }
}
