import XCTest
@testable import HermesMobile

/// The module homes' last-good cache: one server's answer never shows under another, an earlier
/// day's answer is not handed back, and sign-out or removal drops only that server's entries.
@MainActor
final class ModuleHomeCacheTests: XCTestCase {
    private struct Home: Equatable { let name: String }
    private struct Status: Equatable { let level: Int }

    private let home = URL(string: "https://home.example.com")!
    private let work = URL(string: "https://work.example.com")!

    func testOneServersHomeNeverShowsUnderAnother() {
        let cache = ModuleHomeCache()
        cache.save(Home(name: "home's goals"), for: home)

        XCTAssertEqual(cache.value(Home.self, for: home), Home(name: "home's goals"))
        XCTAssertNil(cache.value(Home.self, for: work), "another server starts from its placeholder")

        cache.save(Home(name: "work's goals"), for: work)
        XCTAssertEqual(cache.value(Home.self, for: home), Home(name: "home's goals"))
        XCTAssertEqual(cache.value(Home.self, for: work), Home(name: "work's goals"))
    }

    func testTheSameHostOnAnotherPortOrPathIsAnotherServer() {
        let cache = ModuleHomeCache()
        cache.save(Home(name: "8787"), for: URL(string: "http://localhost:8787")!)

        XCTAssertNil(cache.value(Home.self, for: URL(string: "http://localhost:8788")!))
        XCTAssertNil(cache.value(Home.self, for: URL(string: "http://localhost:8787/other")!))
    }

    func testASlotReachesOnlyItsOwnServer() {
        let cache = ModuleHomeCache()
        let homeSlot = cache.slot(for: home)
        let workSlot = cache.slot(for: work)

        homeSlot.save(Home(name: "home's goals"))
        XCTAssertNil(workSlot.value(Home.self))

        // Removing through one server's slot leaves the other server's answer alone.
        workSlot.save(Home(name: "work's goals"))
        workSlot.remove(Home.self)
        XCTAssertNil(workSlot.value(Home.self))
        XCTAssertEqual(homeSlot.value(Home.self), Home(name: "home's goals"))
    }

    func testEachKindOfAnswerIsKeptOnItsOwn() {
        let cache = ModuleHomeCache()
        cache.save(Home(name: "goals"), for: home)
        cache.save(Status(level: 2), for: home)

        cache.remove(Status.self, for: home)

        XCTAssertNil(cache.value(Status.self, for: home))
        XCTAssertEqual(cache.value(Home.self, for: home), Home(name: "goals"))
    }

    func testSignOutOrRemovalDropsOnlyThatServersAnswers() {
        let cache = ModuleHomeCache()
        cache.save(Home(name: "home's goals"), for: home)
        cache.save(Status(level: 1), for: home)
        cache.save(Home(name: "work's goals"), for: work)

        cache.remove(for: home)

        XCTAssertNil(cache.value(Home.self, for: home))
        XCTAssertNil(cache.value(Status.self, for: home))
        XCTAssertEqual(cache.value(Home.self, for: work), Home(name: "work's goals"))
    }

    /// The drawer's note and the module's screen share a slot. A GET sent before a POST was
    /// answered can come back after it; it must not write over what the POST answered.
    func testAReadSentBeforeANewerAnswerDoesNotWriteOverIt() throws {
        var clock = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-03T17:00:00Z"))
        let slot = ModuleHomeCache(now: { clock }).slot(for: home)
        slot.save(Home(name: "morning"), sentAt: slot.stamp())

        let slowReadSentAt = slot.stamp()
        clock = clock.addingTimeInterval(1)
        slot.save(Home(name: "after the write"))  // the write's own answer, as of now
        clock = clock.addingTimeInterval(1)
        slot.save(Home(name: "slow read"), sentAt: slowReadSentAt)
        XCTAssertEqual(slot.value(Home.self), Home(name: "after the write"))

        // A read sent after the write is news again.
        slot.save(Home(name: "later read"), sentAt: slot.stamp())
        XCTAssertEqual(slot.value(Home.self), Home(name: "later read"))
    }

    /// A read still in flight at sign-out holds a slot made before it; its answer is not kept,
    /// so the signed-out server's home doesn't come back.
    func testAReadThatComesBackAfterSignOutDoesNotRefillTheServer() {
        let cache = ModuleHomeCache()
        let inFlight = cache.slot(for: home)
        let sentAt = inFlight.stamp()
        let workSlot = cache.slot(for: work)
        workSlot.save(Home(name: "work's goals"))

        cache.remove(for: home)
        inFlight.save(Home(name: "home's goals"), sentAt: sentAt)
        inFlight.save(Status(level: 1))

        XCTAssertNil(cache.value(Home.self, for: home))
        XCTAssertNil(cache.value(Status.self, for: home))
        XCTAssertNil(inFlight.value(Home.self))
        XCTAssertEqual(workSlot.value(Home.self), Home(name: "work's goals"), "another server's slot is untouched")

        // Signed in again, the server's new screens get a slot that works.
        let again = cache.slot(for: home)
        again.save(Home(name: "home again"))
        XCTAssertEqual(again.value(Home.self), Home(name: "home again"))
        XCTAssertNil(inFlight.value(Home.self), "the retired slot still reads nothing")
    }

    func testAnAnswerFromAnEarlierDayIsNotHandedBack() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        // 11:50 PM on Nov 3 in New York.
        var clock = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-04T04:50:00Z"))
        let cache = ModuleHomeCache(now: { clock }, calendar: calendar)
        cache.save(Home(name: "tonight"), for: home)
        XCTAssertEqual(cache.value(Home.self, for: home), Home(name: "tonight"))

        clock = clock.addingTimeInterval(20 * 60)  // 12:10 AM on Nov 4
        XCTAssertNil(cache.value(Home.self, for: home), "yesterday's tonight is not today's")

        cache.save(Home(name: "tomorrow"), for: home)
        XCTAssertEqual(cache.value(Home.self, for: home), Home(name: "tomorrow"))
    }
}
