import XCTest
@testable import HermesMobile

/// How the days he wrote hang in the tree (DESIGN.md § The world).
@MainActor
final class BookLanternsTests: XCTestCase {
    private func hung(_ count: Int, isTodayLit: Bool = false) -> [BookLantern] { BookLantern.hung(count: count, isTodayLit: isTodayLit) }

    /// How many days one lantern stands for.
    private func days(_ lantern: BookLantern) -> Int { lantern.kind == .month ? BookLantern.month : 1 }

    func testTheFirstDaysEachHaveTheirOwn() {
        XCTAssertEqual(hung(0), [])
        XCTAssertEqual(hung(-1), [])
        XCTAssertEqual(hung(1), [BookLantern(kind: .day, spot: 0)])
        XCTAssertEqual(hung(59).map(\.spot), Array(0..<59))
        XCTAssertTrue(hung(59).allSatisfy { $0.kind == .day })
    }

    func testTheOldestThirtyGatherOnceThirtyNewerHangSingly() {
        let lanterns = hung(60)
        XCTAssertEqual(lanterns.filter { $0.kind == .month }, [BookLantern(kind: .month, spot: 60)])
        XCTAssertEqual(lanterns.filter { $0.kind == .day }.map(\.spot), Array(30..<60), "the newest thirty stay as they were")
        XCTAssertEqual(hung(89).filter { $0.kind == .month }.count, 1)
        XCTAssertEqual(hung(90).filter { $0.kind == .month }.count, 2)
    }

    func testEveryDayIsAlwaysThere() {
        for count in 0...4000 { XCTAssertEqual(hung(count).reduce(0) { $0 + days($1) }, count, "\(count)") }
    }

    func testOnlyOneIsAddedEachDayUntilAMonthGathers() {
        for count in 1...4000 {
            let before = hung(count - 1), after = hung(count)
            if count >= 60, count.isMultiple(of: 30) {
                XCTAssertEqual(after.filter { $0.kind == .month }.dropLast(), before.filter { $0.kind == .month }[...], "\(count): the older months stay")
                XCTAssertEqual(after.filter { $0.kind == .day }.dropLast(), before.filter { $0.kind == .day }.dropFirst(30), "\(count): and the newer days")
            } else {
                XCTAssertEqual(Array(after.dropLast()), before, "\(count)")
            }
        }
    }

    func testNoTwoHangInOnePlace() {
        for count in 0...4000 {
            let spots = hung(count).map(\.spot)
            XCTAssertEqual(Set(spots).count, spots.count, "\(count)")
            XCTAssertTrue(spots.allSatisfy(BookArt.lanternSpots.indices.contains), "\(count)")
        }
    }

    func testTheTreeStaysATree() {
        XCTAssertEqual(hung(365).count, 46, "a year")
        XCTAssertEqual(hung(1826).count, 115, "five")
    }

    func testTodaysHangsLastAndLargestWhateverItsNumber() {
        for count in [1, 29, 59, 60, 365, 1000] {
            let lanterns = hung(count, isTodayLit: true)
            XCTAssertEqual(lanterns.last?.kind, .today, "\(count)")
            XCTAssertEqual(lanterns.filter { $0.kind == .today }.count, 1)
            XCTAssertEqual(lanterns.map(\.spot), hung(count).map(\.spot), "being today's moves nothing")
        }
        let (day, month, today) = (BookLantern(kind: .day, spot: 0), BookLantern(kind: .month, spot: 60), BookLantern(kind: .today, spot: 1))
        XCTAssertGreaterThan(month.size, day.size)
        XCTAssertGreaterThan(month.glowRadius, day.glowRadius)
        XCTAssertGreaterThan(today.size, month.size)
        XCTAssertGreaterThan(today.glowRadius, month.glowRadius)
    }
}
