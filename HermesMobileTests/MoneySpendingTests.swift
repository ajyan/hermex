import SwiftUI
import XCTest
@testable import HermesMobile

/// Spending on the synthetic `spending.json`, which `finance/sync/money_fixture.py` writes through
/// the real `money_spending.py`: Tuesday Oct 20, 2026, ten days before a Friday payday.
@MainActor
final class MoneySpendingTests: XCTestCase {
    private func fixture() throws -> MoneySpending {
        try MoneySpending.decode(MoneyModelsTests.fixture("spending.json"))
    }

    // MARK: Category fixes

    func testDecodesMerchantAndUnplaced() throws {
        let s = try fixture()
        XCTAssertTrue(s.canFix)
        XCTAssertEqual(s.fixes, [])
        XCTAssertEqual(s.unplaced.count, 9)
        XCTAssertTrue(s.unplaced.allSatisfy { !$0.txns.isEmpty && $0.count == $0.txns.count })
        XCTAssertTrue(s.transactions.contains { $0.merchant != nil && $0.description != nil })
        let first = try XCTUnwrap(s.unplaced.first)
        XCTAssertEqual(s.transactions(first.txns).count, first.txns.count)
    }

    func testOldFileHidesFixControls() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: MoneyModelsTests.fixture("spending.json")) as? [String: Any])
        object["fixes"] = nil
        object["unplaced"] = nil
        object["transactions"] = (object["transactions"] as? [[String: Any]])?.map { row in
            var row = row
            row["merchant"] = nil
            return row
        }
        let s = try MoneySpending.decode(JSONSerialization.data(withJSONObject: object))
        XCTAssertFalse(s.canFix)
        XCTAssertTrue(s.unplaced.isEmpty)
        XCTAssertNil(s.transactions.first?.merchant)
        XCTAssertFalse(s.transactions.isEmpty)
    }

    func testFixEndpointPaths() throws {
        XCTAssertEqual(Endpoint.moneyFix.path, "/api/money/fix")
        XCTAssertEqual(Endpoint.moneyFixRemove.path, "/api/money/fix/remove")
    }

    func testMoneyGroupHasFifteenCases() {
        XCTAssertEqual(MoneyGroup.allCases.count, 15)
        XCTAssertEqual(MoneyGroup.notSpending.rawValue, "not_spending")
        XCTAssertEqual(MoneyGroup.notSpending.name, "Not spending")
        XCTAssertEqual(MoneyGroup.food.name, "Food & drink")
        XCTAssertFalse(MoneyGroup.allCases.map(\.rawValue).contains("other"))
    }

    // MARK: Decoding

    func testFixtureDecodesEverySection() throws {
        let s = try fixture()
        let month = try XCTUnwrap(s.month)
        XCTAssertEqual(month.start, "2026-10-01")
        XCTAssertEqual(month.end, "2026-10-20")
        XCTAssertEqual(month.spent, month.categories.map(\.amount).reduce(0, +), accuracy: 0.02)
        XCTAssertEqual(month.categories.first?.key, "home")
        XCTAssertEqual(month.usual?.months, 3)
        XCTAssertEqual(s.payday?.next, "2026-10-30")
        XCTAssertEqual(s.payday?.due.count, 4)
        XCTAssertEqual(s.flags.map(\.kind), [.twice, .fee, .fee, .creep, .unusual])
        XCTAssertFalse(s.due.isEmpty)
        XCTAssertEqual(s.cashFlow.filter { !$0.partial }.map(\.month), ["2026-07", "2026-08", "2026-09"])
        XCTAssertEqual(s.weeks.count, 12)
        XCTAssertGreaterThan(s.interest?.total ?? 0, 0)
        XCTAssertEqual(s.account("fx-card")?.label, "Sapphire Card ··1934")
        XCTAssertEqual(s.account("fx-card")?.limit, 10_000)
        XCTAssertNotNil(s.asOf)
    }

    func testEveryCategoryAndFlagFindsItsTransactions() throws {
        let s = try fixture()
        for category in s.month?.categories ?? [] {
            XCTAssertEqual(s.transactions(category.txns).count, category.txns.count, category.name)
        }
        for flag in s.flags {
            XCTAssertEqual(s.transactions(flag.txns).count, flag.txns.count, flag.title)
            XCTAssertTrue(flag.question.hasSuffix("?"))
        }
    }

    func testDecodingToleratesMissingAndBadFields() throws {
        let json = """
        {"as_of": "nope", "month": {"spent": 12.5, "categories": [{"key": "food", "amount": 12.5}, {"amount": 3}]},
         "payday": {"left": 4}, "flags": [{"kind": "new-kind", "title": "Something"}, {"kind": "fee"}],
         "cash_flow": [{"month": "2026-10", "in": 1, "out": 2, "partial": true}], "extra": [1, 2]}
        """
        let s = try MoneySpending.decode(Data(json.utf8))
        XCTAssertNil(s.asOf)
        XCTAssertEqual(s.month?.categories.map(\.key), ["food"])
        XCTAssertEqual(s.month?.categories.first?.name, "Food")
        XCTAssertNil(s.month?.usual)
        XCTAssertNil(s.payday, "A payday without a date is dropped")
        XCTAssertEqual(s.flags.map(\.kind), [.other])
        XCTAssertEqual(s.flags.first?.question, "Something")
        XCTAssertTrue(s.months.isEmpty && s.year == nil)
        XCTAssertTrue(s.due.isEmpty && s.accounts.isEmpty)
    }

    // MARK: Copy

    func testHeadlineAgainstTheUsual() throws {
        let s = try fixture()
        XCTAssertEqual(MoneySpendingCopy.monthTitle(s.month), "Spent in October")
        let line = MoneySpendingCopy.usualLine(s, hidden: false)
        XCTAssertTrue(line.hasSuffix("more than usual by Oct 20"), line)
        XCTAssertEqual(MoneySpendingCopy.usualLine(s, hidden: true), "$•••••• more than usual by Oct 20")
        XCTAssertEqual(MoneyFormat.versusUsual(100, usual: 98, hidden: false), "About usual")
        XCTAssertEqual(MoneyFormat.versusUsual(40, usual: 100, hidden: false), "$60 less than usual")
    }

    func testNoUsualSaysWhereTheLogStarts() throws {
        let json = #"{"history_start": "2026-10-03", "month": {"start": "2026-10-01", "end": "2026-10-20", "spent": 10}}"#
        let s = try MoneySpending.decode(Data(json.utf8))
        XCTAssertEqual(MoneySpendingCopy.usualLine(s, hidden: false), "No usual yet: the log starts Oct 3")
    }

    func testDotsRunToPaydayWithBillsFilled() throws {
        let s = try fixture()
        let payday = try XCTUnwrap(s.payday)
        let days = MoneySpendingCopy.daysUntil(payday, today: s.month?.end)
        XCTAssertEqual(days.count, 10)
        XCTAssertEqual(days.first?.day, "2026-10-21")
        XCTAssertEqual(days.last, .init(day: "2026-10-30", state: "ask"))
        XCTAssertEqual(days.filter { $0.state == "done" }.map(\.day), payday.due.map(\.day))
        XCTAssertEqual(MoneySpendingCopy.dotsLabel(days), "10 days to payday, 4 days with a bill")
        XCTAssertEqual(MoneySpendingCopy.leftLabel(payday, s), "Left after 4 bills in Everyday Checking ··4821")
        XCTAssertEqual(MoneySpendingCopy.weekdayLabel(payday.next), "Fri, Oct 30")
    }

    func testTheRestOfThirtyDaysSkipsTheBillsBeforePayday() throws {
        let s = try fixture()
        // Verizon comes out of a card before payday, so it isn't one of payday's bills.
        XCTAssertEqual(MoneySpendingCopy.laterBills(s).map(\.name),
                       ["Verizon Wireless", "Rent Property Mgmt", "Con Edison", "Netflix", "Spectrum Internet",
                        "Spotify USA", "Cash Back Card"])
        XCTAssertEqual(MoneySpendingCopy.laterBillsToggle(7, showsAll: false), "Show 7 more bills")
        XCTAssertEqual(MoneySpendingCopy.laterBillsToggle(1, showsAll: false), "Show 1 more bill")
        XCTAssertEqual(MoneySpendingCopy.laterBillsToggle(7, showsAll: true), "Show fewer")
        // The same bill name on the same day from another account is its own bill, never dropped.
        let json = #"""
        {"payday": {"next": "2026-10-30", "due": [{"day": "2026-10-25", "name": "Card Payment", "amount": 100, "account": "a"}]},
         "due": [{"day": "2026-10-25", "name": "Card Payment", "amount": 100, "account": "a"},
                 {"day": "2026-10-25", "name": "Card Payment", "amount": 40, "account": "b"}]}
        """#
        let twin = try MoneySpending.decode(Data(json.utf8))
        XCTAssertEqual(MoneySpendingCopy.laterBills(twin).map(\.account), ["b"])
        var noPayday = s
        noPayday.payday = nil
        XCTAssertEqual(MoneySpendingCopy.laterBills(noPayday), s.due, "Without a payday every bill is the rest")
    }

    func testFooterKeepsTheBankCheckWithoutReadOnly() throws {
        let footer = MoneySpendingCopy.footer(try fixture())
        XCTAssertFalse(footer.contains("Read-only"), footer)
        XCTAssertTrue(footer.contains("check important figures with your bank"), footer)
    }

    // MARK: Months and the year

    func testMonthsStepBackToWhereTheLogStarts() throws {
        let s = try fixture()
        XCTAssertEqual(s.months.map(\.month), ["2026-10", "2026-09", "2026-08", "2026-07", "2026-06"])
        let october = s.months[0], september = s.months[1]
        XCTAssertTrue(october.current && october.partial)
        XCTAssertEqual(october.summary.categories, s.month?.categories)
        XCTAssertEqual(october.summary.usual?.spent, s.month?.usual?.spent)
        XCTAssertEqual(october.pace?.days, 31)
        XCTAssertEqual(october.pace?.actual.count, 20)
        XCTAssertEqual(october.pace?.actual.last ?? 0, october.summary.spent, accuracy: 0.01)
        XCTAssertEqual(october.stands.map(\.title), ["Subscriptions up $189", "Food & drink up $158", "Noodle Bar Brooklyn charged twice"])
        XCTAssertEqual(september.summary.usual?.from, "2026-07")
        XCTAssertFalse(september.partial)
        for month in s.months {
            XCTAssertEqual(s.transactions(month.txns).count, month.txns.count, month.month)
        }
    }

    func testAnOlderFileStillShowsThisMonth() throws {
        let json = #"{"month": {"start": "2026-10-01", "end": "2026-10-20", "spent": 10, "categories": [{"key": "food", "amount": 10, "txns": ["a"]}]}}"#
        let s = try MoneySpending.decode(Data(json.utf8))
        XCTAssertEqual(s.monthDetails.map(\.month), ["2026-10"])
        XCTAssertTrue(s.monthDetails[0].current)
        XCTAssertEqual(s.monthDetails[0].txns, ["a"])
        XCTAssertNil(s.monthDetails[0].pace)
    }

    func testMonthWords() throws {
        let s = try fixture()
        let october = s.months[0], september = s.months[1], june = s.months[4]
        XCTAssertEqual(MoneySpendingCopy.monthLabel(october.month), "October 2026")
        XCTAssertEqual(MoneySpendingCopy.monthNote(october, historyStart: s.historyStart), "So far · Oct 1–20")
        XCTAssertEqual(MoneySpendingCopy.monthNote(september, historyStart: s.historyStart), "Full month")
        XCTAssertEqual(MoneySpendingCopy.monthNote(june, historyStart: s.historyStart), "From Jun 20")
        XCTAssertEqual(MoneySpendingCopy.usualLine(october, historyStart: s.historyStart, hidden: false), "$316 more than usual by Oct 20")
        XCTAssertEqual(MoneySpendingCopy.usualLine(september, historyStart: s.historyStart, hidden: false), "$415 less than usual")
        XCTAssertEqual(MoneySpendingCopy.usualLine(june, historyStart: s.historyStart, hidden: false), "No usual yet: the log starts Jun 20")
        XCTAssertNil(MoneySpendingCopy.keptLine(october, hidden: false))
        XCTAssertEqual(MoneySpendingCopy.keptLine(september, hidden: false), "Kept $1,899 of the $5,734 that came in")
        XCTAssertEqual(MoneySpendingCopy.against(september), "against Jul–Aug")
        XCTAssertEqual(MoneySpendingCopy.against(s.months[2]), "against July")
        XCTAssertEqual(MoneySpendingCopy.paceCaption(september), "Dotted: your usual running total, Jul–Aug. September stayed under it all month.")
        XCTAssertEqual(MoneySpendingCopy.logCount(september, count: 53), "53 in September")
        XCTAssertEqual(MoneySpendingCopy.kept(income: 100, spent: 300, hidden: false), "Spent $200 more than the $100 that came in")
    }

    func testRingSlicesKeepTheirPlaceAndColor() throws {
        let s = try fixture()
        let september = s.months[1].summary.categories
        let slices = MoneySpendingCopy.slices(september)
        XCTAssertEqual(slices.map(\.key), HermexSeries.order.filter { key in slices.contains { $0.key == key } })
        XCTAssertEqual(slices.map(\.amount).reduce(0, +), s.months[1].summary.spent, accuracy: 0.02)
        XCTAssertEqual(slices.last?.name, "Everything else", "Loans and fees fold into the gray slice")
        XCTAssertEqual(HermexSeries.key(for: "loans"), "rest")
        XCTAssertEqual(HermexSeries.key(for: nil), "rest")
        XCTAssertEqual(MoneySpendingCopy.share(0.4, of: 100), "<1%")
        XCTAssertEqual(MoneySpendingCopy.share(57.4, of: 100), "57%")
    }

    func testTheLogGroupsByDayNewestFirst() throws {
        let s = try fixture()
        let groups = MoneySpendingCopy.byDay(s.transactions(s.months[0].txns))
        XCTAssertEqual(groups.first?.day, "2026-10-20")
        XCTAssertEqual(groups.map(\.day), groups.map(\.day).sorted(by: >))
        XCTAssertEqual(Set(groups.map(\.day)).count, groups.count)
        XCTAssertEqual(MoneySpendingCopy.signedCents(-53.75, hidden: false), "$53.75")
        XCTAssertEqual(MoneySpendingCopy.signedCents(2867.15, hidden: false), "+$2,867.15")
    }

    func testTheYear() throws {
        let year = try XCTUnwrap(try fixture().year)
        XCTAssertEqual(year.spent, 16796.25, accuracy: 0.01)
        XCTAssertEqual(year.fullMonth ?? 0, 4112.16, accuracy: 0.01)
        XCTAssertEqual(year.months.map(\.partial), [true, false, false, false, true])
        XCTAssertEqual(year.best?.month, "2026-09")
        XCTAssertEqual(year.toughest?.note, "Shopping $527, food & drink $1,070")
        XCTAssertEqual(year.places.first?.name, "Trader Joe's")
        XCTAssertEqual(year.stands.count, 4)
        XCTAssertEqual(MoneySpendingCopy.yearSince(year), "From Jun 20, when your history starts. It fills in as the log grows.")
        XCTAssertEqual(MoneySpendingCopy.yearMonthTitle("Best month", try XCTUnwrap(year.best)), "Best month: September")
        XCTAssertEqual(MoneySpendingCopy.sparkSpan(year.months), "Jul → Oct")
        let subscriptions = try XCTUnwrap(year.categories.first { $0.key == "subscriptions" })
        XCTAssertEqual(MoneySpendingCopy.sparkline(subscriptions, year.months), [27.48, 27.48, 27.48, 216.48])
    }

    // MARK: Worth a look

    private func stand(_ title: String, txns: [String]) throws -> MoneySpending.Stand {
        try JSONDecoder().decode(MoneySpending.Stand.self, from: JSONSerialization.data(withJSONObject: [
            "kind": "up", "group": "food", "title": title, "detail": "why", "question": title + "?", "txns": txns,
        ]))
    }

    private func flag(_ title: String, amount: Double?, txns: [String]) throws -> MoneySpending.Flag {
        var object: [String: Any] = ["kind": "fee", "title": title, "day": "2026-10-10", "txns": txns]
        object["amount"] = amount
        return try JSONDecoder().decode(MoneySpending.Flag.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func testWorthALookMergesAndOrders() throws {
        let stands = [try stand("Food up", txns: ["a"]), try stand("Shopping up", txns: ["b"])]
        let flags = [try flag("Small fee", amount: 3, txns: ["c"]), try flag("No amount", amount: nil, txns: ["d"]),
                     try flag("Big charge", amount: 189, txns: ["e"])]
        let items = MoneySpendingCopy.worthALook(stands: stands, flags: flags)
        XCTAssertEqual(items.map(\.title), ["Food up", "Shopping up", "Big charge", "Small fee", "No amount"])
        XCTAssertEqual(items.first?.group, "food")
        XCTAssertNil(items.first?.symbol, "A stand-out wears its group's dot")
        XCTAssertEqual(items[2].symbol, flags[2].symbol)
        XCTAssertEqual(items[2].question, flags[2].question)
        XCTAssertEqual(Set(items.map(\.id)).count, items.count)
    }

    func testWorthALookDropsDuplicateFlag() throws {
        let stands = [try stand("Food up", txns: ["a", "b"]), try stand("Noodle Bar charged twice", txns: ["c"])]
        let flags = [
            try flag("Inside one stand", amount: 50, txns: ["a", "b"]),
            try flag("Across two stands", amount: 40, txns: ["b", "c"]),
            try flag("No charges", amount: 30, txns: []),
            try flag("Noodle Bar charged twice", amount: 20, txns: ["z"]),
        ]
        // Only the charges decide: a flag sharing a stand-out's title but not its charges stays.
        XCTAssertEqual(MoneySpendingCopy.worthALook(stands: stands, flags: flags).map(\.title),
                       ["Food up", "Noodle Bar charged twice", "Across two stands", "No charges", "Noodle Bar charged twice"])

        // October: the duplicate and the renewal are already stand-outs; the rest follow by amount.
        let s = try fixture()
        XCTAssertEqual(MoneySpendingCopy.worthALook(s, s.months[0]).map(\.title),
                       ["Subscriptions up $189", "Food & drink up $158", "Noodle Bar Brooklyn charged twice",
                        "Con Edison keeps going up", "Monthly Service Fee", "Foreign Transaction Fee"])
        // The flags cover the last 45 days, so an earlier month shows its own stand-outs alone.
        XCTAssertEqual(MoneySpendingCopy.worthALook(s, s.months[1]).map(\.title), s.months[1].stands.map(\.title))
    }

    func testWorthALookRowOpensTheChargesBehindIt() throws {
        let s = try fixture()
        let october = MoneySpendingCopy.worthALook(s, s.months[0])
        // Each row carries the charges behind it, a stand-out's and a flag's alike.
        XCTAssertEqual(october[0].txns, s.months[0].stands[0].txns)
        let conEd = try XCTUnwrap(october.first { $0.title == "Con Edison keeps going up" })
        XCTAssertEqual(conEd.txns, try XCTUnwrap(s.flags.first { $0.title == conEd.title }).txns)
        XCTAssertEqual(MoneySpendingCopy.worthCharges(october[0], in: s).map(\.name),
                       ["Blink Fitness Annual", "Netflix", "Spotify USA"])
        // A row with no charges behind it has nothing to open.
        let kept = try XCTUnwrap(MoneySpendingCopy.worthALook(s, s.months[1]).first { $0.title.hasPrefix("You kept") })
        XCTAssertTrue(MoneySpendingCopy.worthCharges(kept, in: s).isEmpty)

        // A tap opens a row, a second closes it, and another row's tap moves the one open.
        XCTAssertEqual(MoneySpendingCopy.worthOpen(tapping: "a", open: nil), "a")
        XCTAssertNil(MoneySpendingCopy.worthOpen(tapping: "a", open: "a"))
        XCTAssertEqual(MoneySpendingCopy.worthOpen(tapping: "b", open: "a"), "b")
    }

    func testChargeCaptionNamesItsAccountAndGroup() throws {
        let s = try fixture()
        let netflix = try XCTUnwrap(s.transactions.first { $0.name == "Netflix" })
        let account = s.account(netflix.account)
        XCTAssertEqual(MoneySpendingCopy.chargeCaption(netflix, account: account, showsGroup: true),
                       "Cash Back Card ··7710 · Subscriptions")
        // Under a group's own row the group would repeat its header.
        XCTAssertEqual(MoneySpendingCopy.chargeCaption(netflix, account: account, showsGroup: false), "Cash Back Card ··7710")
        XCTAssertEqual(MoneySpendingCopy.chargeCaption(netflix, account: nil, showsGroup: true), "Subscriptions")
        XCTAssertNil(MoneySpendingCopy.chargeCaption(netflix, account: nil, showsGroup: false))
    }

    func testTopThreeThenShowAll() throws {
        // October: three stand-outs and three flags; the biggest flag takes the third row.
        let s = try fixture()
        let october = MoneySpendingCopy.worthALook(s, s.months[0])
        let top = MoneySpendingCopy.worthVisible(october, showsAll: false)
        XCTAssertEqual(top.shown.map(\.title), ["Subscriptions up $189", "Food & drink up $158", "Con Edison keeps going up"])
        XCTAssertEqual(top.toggle, "Show all 6")
        let every = MoneySpendingCopy.worthVisible(october, showsAll: true)
        XCTAssertEqual(every.shown, october)
        XCTAssertEqual(every.toggle, "Show fewer")

        // One stand-out: the flags fill in by amount. No flags: the first three stand-outs.
        let one = MoneySpendingCopy.worthALook(stands: [try stand("Food up", txns: ["a"])], flags: [
            try flag("Small", amount: 3, txns: ["c"]), try flag("Big", amount: 90, txns: ["d"]), try flag("Mid", amount: 9, txns: ["e"]),
        ])
        XCTAssertEqual(MoneySpendingCopy.worthVisible(one, showsAll: false).shown.map(\.title), ["Food up", "Big", "Mid"])
        let standsOnly = MoneySpendingCopy.worthALook(stands: try ["A", "B", "C", "D"].map { try stand($0, txns: []) }, flags: [])
        XCTAssertEqual(MoneySpendingCopy.worthVisible(standsOnly, showsAll: false).shown.map(\.title), ["A", "B", "C"])
        let september = MoneySpendingCopy.worthALook(s, s.months[1])
        XCTAssertEqual(MoneySpendingCopy.worthVisible(september, showsAll: false).shown, september)
        XCTAssertNil(MoneySpendingCopy.worthVisible(september, showsAll: false).toggle)

        // The log's plain preview.
        let six = Array(1...6)
        let preview = MoneySpendingCopy.preview(six, limit: 3, showsAll: false)
        XCTAssertEqual(preview.shown, [1, 2, 3])
        XCTAssertEqual(preview.toggle, "Show all 6")
        let all = MoneySpendingCopy.preview(six, limit: 3, showsAll: true)
        XCTAssertEqual(all.shown, six)
        XCTAssertEqual(all.toggle, "Show fewer")
        let fits = MoneySpendingCopy.preview([1, 2, 3], limit: 3, showsAll: false)
        XCTAssertEqual(fits.shown, [1, 2, 3])
        XCTAssertNil(fits.toggle)
    }

    func testMoneyCardCountsWhatSpendingShows() throws {
        let s = try fixture()
        XCTAssertEqual(MoneySpendingCopy.worthALookCount(s), MoneySpendingCopy.worthALook(s, s.months[0]).count)
        XCTAssertEqual(MoneySpendingCopy.worthALookCount(s), 6)
        let older = try MoneySpending.decode(Data(#"{"flags": [{"kind": "fee", "title": "A fee", "amount": 3}]}"#.utf8))
        XCTAssertEqual(MoneySpendingCopy.worthALookCount(older), 1, "Without this month's detail, the flags alone")
        XCTAssertEqual(MoneySpendingCopy.worthALookLabel(6), "6 things worth a look")
        XCTAssertEqual(MoneySpendingCopy.worthALookLabel(1), "1 thing worth a look")
    }

    func testMoneyCardPipsCapAtSixWithOverflow() {
        XCTAssertEqual(MoneySpendingCopy.worthALookPips(6).shown, 6)
        XCTAssertNil(MoneySpendingCopy.worthALookPips(6).overflow)
        XCTAssertEqual(MoneySpendingCopy.worthALookPips(9).shown, 6)
        XCTAssertEqual(MoneySpendingCopy.worthALookPips(9).overflow, "+3")
        XCTAssertEqual(MoneySpendingCopy.worthALookPips(2).shown, 2)
    }

    // MARK: Against the usual, at a glance

    func testUsualMarkPointsTheWayWithTheGap() {
        let over = MoneySpendingCopy.usualMark(675.70, usual: 517.70, hidden: false)
        XCTAssertEqual(over.symbol, "arrow.up")
        XCTAssertEqual(over.text, "$158")
        XCTAssertEqual(over.spoken, "158 dollars more than usual")
        let under = MoneySpendingCopy.usualMark(40, usual: 100, hidden: false)
        XCTAssertEqual(under.symbol, "arrow.down")
        XCTAssertEqual(under.text, "$60")
        XCTAssertEqual(under.spoken, "60 dollars less than usual")
        let about = MoneySpendingCopy.usualMark(100, usual: 98, hidden: false)
        XCTAssertEqual(about.symbol, "equal")
        XCTAssertEqual(about.text, "usual")
        XCTAssertEqual(about.spoken, "About usual")
        XCTAssertEqual(MoneySpendingCopy.usualMark(2_500, usual: 1_000, hidden: false).spoken, "1,500 dollars more than usual")
    }

    func testUsualMarkHidesTheGapButKeepsTheWay() {
        let hidden = MoneySpendingCopy.usualMark(675.70, usual: 517.70, hidden: true)
        XCTAssertEqual(hidden.symbol, "arrow.up")
        XCTAssertEqual(hidden.text, MoneyFormat.mask)
        XCTAssertEqual(hidden.spoken, "More than usual")
        XCTAssertEqual(MoneySpendingCopy.usualMark(40, usual: 100, hidden: true).spoken, "Less than usual")
    }

    // MARK: Charts

    func testPaceDomainFitsTheLinesWithRoomForTheLabel() throws {
        let pace = MoneySpending.Pace(days: 31, actual: [2_000, 2_400, 3_000], usual: [2_100, 2_300, 2_500, 3_400])
        let domain = MoneySpendingCopy.paceDomain(pace)
        XCTAssertEqual(domain.lowerBound, 2_000 - 1_400 * 0.1, accuracy: 0.001, "Starts just under the lower line")
        XCTAssertEqual(domain.upperBound, 3_400 + 1_400 * 0.25, accuracy: 0.001, "Headroom over the higher line")
        // Every point of both lines, the usual's end and the latest day's dot, stays inside.
        for value in pace.actual + (pace.usual ?? []) { XCTAssertTrue(domain.contains(value)) }
        let fromZero = MoneySpendingCopy.paceDomain(MoneySpending.Pace(days: 30, actual: [10, 400], usual: [20, 500]))
        XCTAssertEqual(fromZero.lowerBound, 0, "Never below zero")
        let flat = MoneySpendingCopy.paceDomain(MoneySpending.Pace(days: 30, actual: [50, 50], usual: nil))
        XCTAssertEqual(flat.lowerBound, 0)
        XCTAssertGreaterThan(flat.upperBound, 50)
        let empty = MoneySpendingCopy.paceDomain(MoneySpending.Pace(days: 30, actual: [], usual: nil))
        XCTAssertEqual(empty, 0...1)
    }

    func testWeekTicksAreAFewSpreadDates() {
        XCTAssertEqual(MoneySpendingCopy.weekTicks(12), [0, 4, 7, 11])
        XCTAssertEqual(MoneySpendingCopy.weekTicks(4), [0, 1, 2, 3])
        XCTAssertEqual(MoneySpendingCopy.weekTicks(2), [0, 1])
        XCTAssertEqual(MoneySpendingCopy.weekTicks(0), [])
    }

    func testSectionOrder() {
        XCTAssertEqual(MoneySpendingView.monthSections.map(\.rawValue),
                       ["headline", "worth", "where", "payday", "weeks", "log", "ask"])
    }

    func testHiddenFlagDetailsMaskEveryAmount() {
        XCTAssertEqual(MoneySpendingCopy.masked("$42.80 on Oct 14 and $1,242.67 later"), "$•••••• on Oct 14 and $•••••• later")
    }

    // MARK: Loading and the screen

    func testMoneyWorksWithoutSpending() async throws {
        let client = try MockMoneyClient.withFixtures()
        client.files[MoneyPaths.spending] = nil
        let model = try await loaded(client)
        XCTAssertEqual(model.state, .ready)
        XCTAssertNil(model.spending)
    }

    func testABadSpendingFileLeavesMoneyReady() async throws {
        let client = try MockMoneyClient.withFixtures()
        client.files[MoneyPaths.spending] = "not json"
        let model = try await loaded(client)
        XCTAssertEqual(model.state, .ready)
        XCTAssertNil(model.spending)
    }

    func testLeavingTheAppHidesAmountsOnSpending() async throws {
        let model = try await loaded(try MockMoneyClient.withFixtures())
        try await host({ appeared in MoneySpendingView(viewModel: model, ask: { _ in }).onAppear(perform: appeared) }) { _ in
            model.toggleReveal()
            NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil)
            XCTAssertTrue(model.isHidden)
        }
    }

    /// Writes Money and Spending as PNGs for manual review, only when `MONEY_RENDERS` names a folder
    /// (`TEST_RUNNER_MONEY_RENDERS=<folder>`). Synthetic fixtures only.
    func testRenderSpendingForReview() async throws {
        guard let folder = ProcessInfo.processInfo.environment["MONEY_RENDERS"] else {
            throw XCTSkip("Set TEST_RUNNER_MONEY_RENDERS to write review renders")
        }
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(true) }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let cases: [(String, UIUserInterfaceStyle, DynamicTypeSize, Bool)] = [
            ("light-revealed", .light, .large, true),
            ("dark-hidden", .dark, .large, false),
            ("light-xxxl-revealed", .light, .xxxLarge, true),
        ]
        for (name, style, typeSize, revealed) in cases {
            let model = try await loaded(try MockMoneyClient.withFixtures())
            if revealed { model.toggleReveal() }
            try await host({ appeared in
                MoneySpendingView(viewModel: model, ask: { _ in }).dynamicTypeSize(typeSize).onAppear(perform: appeared)
            }, size: CGSize(width: 402, height: 2700), style: style) { window in
                try write(window, to: directory.appendingPathComponent("spending-\(name).png"))
            }
            // This month runs past one render (a taller window draws blank), so its foot is a second one.
            try await host({ appeared in
                MoneySpendingView(viewModel: model, ask: { _ in }).defaultScrollAnchor(.bottom)
                    .dynamicTypeSize(typeSize).onAppear(perform: appeared)
            }, size: CGSize(width: 402, height: 2700), style: style) { window in
                try write(window, to: directory.appendingPathComponent("spending-foot-\(name).png"))
            }
            // Worth a look with its first row open on the charges behind it.
            let firstWorth = try XCTUnwrap(MoneySpendingCopy.worthALook(try XCTUnwrap(model.spending), try XCTUnwrap(model.spending?.months.first)).first)
            try await host({ appeared in
                MoneySpendingView(viewModel: model, ask: { _ in }, openWorth: firstWorth.id)
                    .dynamicTypeSize(typeSize).onAppear(perform: appeared)
            }, size: CGSize(width: 402, height: 1400), style: style) { window in
                try write(window, to: directory.appendingPathComponent("spending-worth-open-\(name).png"))
            }
            // Where it went with its first group open, to compare the open row's band with Worth a look's.
            let firstGroup = try XCTUnwrap(model.spending?.months.first?.summary.categories.first)
            try await host({ appeared in
                MoneySpendingView(viewModel: model, ask: { _ in }, picked: firstGroup.key)
                    .dynamicTypeSize(typeSize).onAppear(perform: appeared)
            }, size: CGSize(width: 402, height: 2700), style: style) { window in
                try write(window, to: directory.appendingPathComponent("spending-where-open-\(name).png"))
            }
            // Before payday with the rest of the next 30 days shown.
            try await host({ appeared in
                MoneySpendingView(viewModel: model, ask: { _ in }, showsAllBills: true)
                    .dynamicTypeSize(typeSize).onAppear(perform: appeared)
            }, size: CGSize(width: 402, height: 2700), style: style) { window in
                try write(window, to: directory.appendingPathComponent("spending-bills-open-\(name).png"))
            }
            for (suffix, span, index) in [("september", MoneySpendingView.Span.month, 1), ("year", .year, 0)] {
                try await host({ appeared in
                    MoneySpendingView(viewModel: model, ask: { _ in }, span: span, monthIndex: index)
                        .dynamicTypeSize(typeSize).onAppear(perform: appeared)
                }, size: CGSize(width: 402, height: 2700), style: style) { window in
                    try write(window, to: directory.appendingPathComponent("spending-\(suffix)-\(name).png"))
                }
            }
            try await host({ appeared in
                MoneyView(viewModel: model).dynamicTypeSize(typeSize).onAppear(perform: appeared)
            }, size: CGSize(width: 402, height: 1700), style: style) { window in
                try write(window, to: directory.appendingPathComponent("money-with-spending-\(name).png"))
            }
            try await renderFixScreens(name, style: style, typeSize: typeSize, revealed: revealed, into: directory)
        }
    }

    /// The fix screens over the same fixture: the Needs a group queue, Fix group (unfixed and under a
    /// merchant fix), and Your fixes with three fixes written into the file.
    private func renderFixScreens(_ name: String, style: UIUserInterfaceStyle, typeSize: DynamicTypeSize,
                                  revealed: Bool, into directory: URL) async throws {
        let client = try MockMoneyClient.withFixtures()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: MoneyModelsTests.fixture("spending.json")) as? [String: Any])
        object["fixes"] = [
            ["scope": "merchant", "key": "trader joe's", "name": "Trader Joe's", "group": "food", "count": 18],
            ["scope": "merchant", "key": "kawa shop nyc", "name": "Kawa Shop Nyc", "group": "food", "count": 2],
            ["scope": "charge", "key": "fx-card:fx0255", "name": "Uber Trip", "group": "not_spending", "count": 1],
        ]
        client.files[MoneyPaths.spending] = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        let model = try await loaded(client)
        if revealed { model.toggleReveal() }
        let spending = try XCTUnwrap(model.spending)
        let fixModel = MoneyFixModel(client: ScriptedMoneyFixClient(), reload: {})
        // The first merchant carries a suggestion, drawn as a hint; the second page is the one after
        // placing it, with Back and the Undo note at the foot.
        var suggested = spending
        suggested.unplaced[0].suggest = .food
        let placingModel = MoneyFixModel(client: ScriptedMoneyFixClient(), reload: {})
        _ = await placingModel.place(spending.unplaced[0], in: .food, spending: spending)
        var underWay = MoneyFixQueue(merchants: spending.unplaced)
        underWay.placed(.food)
        // The end after placing every merchant, and after skipping three.
        var allPlaced = MoneyFixQueue(merchants: spending.unplaced)
        var someSkipped = allPlaced
        for index in spending.unplaced.indices {
            allPlaced.placed(.food)
            if index % 3 == 2 { someSkipped.skip() } else { someSkipped.placed(.food) }
        }
        let screens: [(String, AnyView, Bool)] = [
            ("queue", AnyView(MoneyFixQueueSheet(spending: suggested, hidden: !revealed, model: fixModel) {}), false),
            ("queue-placed", AnyView(MoneyFixQueueSheet(spending: spending, hidden: !revealed, model: placingModel,
                                                        queue: underWay) {}), false),
            ("queue-end", AnyView(MoneyFixQueueSheet(spending: spending, hidden: !revealed, model: fixModel,
                                                     queue: allPlaced) {}), false),
            ("queue-end-skipped", AnyView(MoneyFixQueueSheet(spending: spending, hidden: !revealed, model: fixModel,
                                                             queue: someSkipped) {}), false),
            ("fix-sheet", AnyView(MoneyFixSheet(target: MoneyFixTarget(row: try XCTUnwrap(spending.transactions.first { $0.merchant == "corner cafe" }),
                                                                        spending: spending),
                                                hidden: !revealed, model: fixModel)), false),
            ("fix-sheet-fixed", AnyView(MoneyFixSheet(target: MoneyFixTarget(row: try XCTUnwrap(spending.transactions.first { $0.merchant == "trader joe's" }),
                                                                              spending: spending),
                                                      hidden: !revealed, model: fixModel)), false),
            ("your-fixes", AnyView(MoneyYourFixesView(viewModel: model, model: fixModel)), true),
        ]
        // Your fixes sits under Needs a group in Where it went, and on its own card above Ask Atlas on the year.
        try await host({ appeared in
            MoneySpendingView(viewModel: model, ask: { _ in }).dynamicTypeSize(typeSize).onAppear(perform: appeared)
        }, size: CGSize(width: 402, height: 1800), style: style) { window in
            try write(window, to: directory.appendingPathComponent("spending-with-fixes-\(name).png"))
        }
        // Fixes saved and nothing left to place: Your fixes on its own card under Where it went.
        object["unplaced"] = []
        let fixedClient = try MockMoneyClient.withFixtures()
        fixedClient.files[MoneyPaths.spending] = String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
        let fixedModel = try await loaded(fixedClient)
        if revealed { fixedModel.toggleReveal() }
        try await host({ appeared in
            MoneySpendingView(viewModel: fixedModel, ask: { _ in }).dynamicTypeSize(typeSize).onAppear(perform: appeared)
        }, size: CGSize(width: 402, height: 1800), style: style) { window in
            try write(window, to: directory.appendingPathComponent("spending-fixes-only-\(name).png"))
        }
        try await host({ appeared in
            MoneySpendingView(viewModel: model, ask: { _ in }, span: .year).dynamicTypeSize(typeSize).onAppear(perform: appeared)
        }, size: CGSize(width: 402, height: 2700), style: style) { window in
            try write(window, to: directory.appendingPathComponent("spending-year-with-fixes-\(name).png"))
        }
        for (screen, view, inStack) in screens {
            try await host({ appeared in view.dynamicTypeSize(typeSize).onAppear(perform: appeared) },
                           size: CGSize(width: 402, height: 874), style: style, inStack: inStack) { window in
                try write(window, to: directory.appendingPathComponent("spending-\(screen)-\(name).png"))
            }
        }
        // Fix group at the height it opens to: measured on a full window, then drawn at that height.
        if let (_, sheet, _) = screens.first(where: { $0.0 == "fix-sheet" }) {
            final class Fit { var height: CGFloat? }
            let fit = Fit()
            try await host({ appeared in
                sheet.dynamicTypeSize(typeSize).onPreferenceChange(MoneyFixSheetFitKey.self) { height in
                    guard let height else { return }
                    // The latest fit wins; the first lets the render go on.
                    let first = fit.height == nil
                    fit.height = height
                    if first { appeared() }
                }
            }, size: CGSize(width: 402, height: 874), style: style, inStack: false) { _ in }
            let height = min(try XCTUnwrap(fit.height), 874)
            try await host({ appeared in sheet.dynamicTypeSize(typeSize).onAppear(perform: appeared) },
                           size: CGSize(width: 402, height: height), style: style, inStack: false) { window in
                try write(window, to: directory.appendingPathComponent("spending-fix-sheet-fitted-\(name).png"))
            }
        }
    }

    // MARK: The week (the Sunday review's money card)

    func testWeekDetailsDecodeNewestFirst() throws {
        let s = try fixture()
        XCTAssertEqual(s.weekDetails.count, 8)
        XCTAssertEqual(s.weekDetails.first?.start, "2026-10-19")
        XCTAssertTrue(s.weekDetails[0].partial)
        let week = try XCTUnwrap(s.week(starting: "2026-10-12"))
        XCTAssertEqual(week.end, "2026-10-18")
        XCTAssertEqual(week.headline, "Food carried the week")
        XCTAssertEqual(week.spent, 333.6, accuracy: 0.001)
        XCTAssertEqual(week.trend.count, 8)
        XCTAssertEqual(week.trend.last?.start, "2026-10-12")
        XCTAssertEqual(week.categories.map(\.key), ["food", "shopping", "transport"])
        XCTAssertEqual(week.categories.first?.note, "Up 3 weeks in a row")
        XCTAssertEqual(week.odd.map(\.kind), ["bigger", "twice"])
        XCTAssertEqual(week.month?.days, 18)
        XCTAssertNil(s.week(starting: "2025-01-06"))
    }

    func testTheWeeksGroupsMakeTheRing() throws {
        let s = try fixture()
        let week = try XCTUnwrap(s.week(starting: "2026-10-12"))
        let groups = try XCTUnwrap(week.groups)
        XCTAssertEqual(groups.map(\.key), ["food", "transport", "fun", "travel", "other"], "every group, biggest first")
        XCTAssertEqual(groups.map(\.spent).reduce(0, +), week.spent, accuracy: 0.005, "bills and one-time charges stay out")
        XCTAssertEqual(groups.first?.name, "Food & drink")
        XCTAssertEqual(groups.first?.usual, 200.21)
        let slices = MoneySpendingCopy.slices(groups)
        XCTAssertEqual(slices.map(\.key), ["food", "transport", "rest"], "Fun, Travel and Other share the gray slice")
        XCTAssertEqual(slices.last?.name, "Everything else")
        XCTAssertEqual(slices.last?.amount ?? 0, 11.99, accuracy: 0.005)
        XCTAssertEqual(slices.map(\.amount).reduce(0, +), week.spent, accuracy: 0.005)
        XCTAssertEqual(groups.map { MoneySpendingCopy.share($0.spent, of: week.spent) }, ["93%", "3%", "2%", "<1%", "<1%"])
        XCTAssertEqual(MoneySpendingCopy.usualMark(groups[0].spent, usual: groups[0].usual ?? 0, hidden: true).text, MoneyFormat.mask)
    }

    func testAWeekWithoutGroupsKeepsItsCategories() throws {
        let old = try MoneySpending.decode(Data(#"""
        {"week_details": [{"start": "2026-10-12", "spent": 10, "categories": [{"key": "food", "name": "Food & drink", "spent": 10, "trend": [10]}]},
                          {"start": "2026-10-05", "spent": 0, "categories": [], "groups": []},
                          {"start": "2026-09-28", "spent": 4, "groups": [{"key": "fun", "name": "Fun", "spent": 4}, {"name": "No key"}]}]}
        """#.utf8))
        XCTAssertNil(old.week(starting: "2026-10-12")?.groups, "a file from before groups: the card keeps Trends by category")
        XCTAssertEqual(old.week(starting: "2026-10-12")?.categories.count, 1)
        XCTAssertEqual(old.week(starting: "2026-10-05")?.groups, [], "a week with nothing: no section")
        XCTAssertEqual(old.week(starting: "2026-09-28")?.groups?.map(\.key), ["fun"])
        XCTAssertNil(old.week(starting: "2026-09-28")?.groups?.first?.usual)
    }

    func testAFileWithoutWeeksHasNone() throws {
        let s = try MoneySpending.decode(Data(#"{"version": 1, "weeks": [{"start": "2026-10-12", "spent": 10}]}"#.utf8))
        XCTAssertTrue(s.weekDetails.isEmpty)
    }

    func testWeekWords() throws {
        let s = try fixture()
        let week = try XCTUnwrap(s.week(starting: "2026-10-12"))
        XCTAssertEqual(MoneyWeekCopy.range(week), "Oct 12–18")
        XCTAssertEqual(MoneyWeekCopy.lead(week, hidden: false), "$334 day to day, about $19 over a usual week.")
        XCTAssertEqual(MoneyWeekCopy.lead(week, hidden: true), "Over a usual week, day to day.")
        XCTAssertEqual(MoneyWeekCopy.bills(week, hidden: false), "Bills on top: $70 (Spectrum Internet).")
        XCTAssertEqual(MoneyWeekCopy.bills(week, hidden: true), "Bills on top: \(MoneyFormat.mask) (Spectrum Internet).")
        let month = try XCTUnwrap(week.month)
        XCTAssertEqual(MoneyWeekCopy.monthMeta(month, hidden: false), "18 days in, on pace for about $1,409. A usual month is $1,361.")
        XCTAssertEqual(MoneyWeekCopy.delta(month.pace ?? 0, usual: month.usual ?? 0, hidden: false), "About usual")
        XCTAssertEqual(MoneyWeekCopy.delta(244.5, usual: 309.1, hidden: false), "−$65 under")
        XCTAssertEqual(MoneyWeekCopy.delta(244.5, usual: 309.1, hidden: true), "Under")
        XCTAssertEqual(MoneyWeekCopy.categoryMeta(week.categories[0], hidden: false), "Up 3 weeks in a row · usual $200")
        XCTAssertEqual(MoneyWeekCopy.categoryMeta(week.categories[1], hidden: true),
                       "Nothing for 2 weeks, after \(MoneyFormat.mask) · usual \(MoneyFormat.mask)")
        let bigger = MoneyWeekCopy.odd(week.odd[0])
        XCTAssertEqual(bigger.title, "Trader Joe's $116.04")
        XCTAssertEqual(bigger.detail, "Bigger than usual · Oct 17. Usually about $71 there.")
        let quiet = try XCTUnwrap(s.week(starting: "2026-10-05"))
        XCTAssertEqual(quiet.headline, "A quiet week, apart from Blink")
        XCTAssertEqual(MoneyWeekCopy.odd(quiet.odd[0]).detail, "One-time · Oct 6. A renewal, left out of the totals above.")
        XCTAssertEqual(MoneyWeekCopy.range(try XCTUnwrap(s.week(starting: "2026-09-28"))), "Sep 28–Oct 4")
    }

    func testTrendLabelsEveryOtherWeekEndingOnThisOne() throws {
        let trend = try XCTUnwrap(try fixture().week(starting: "2026-10-12")).trend
        XCTAssertEqual(trend.indices.map { MoneyWeekCopy.trendLabel(trend, at: $0) },
                       ["", "Aug 31", "", "Sep 14", "", "Sep 28", "", "Oct 12"])
    }

    func testTheTrendScaleUsesRoundSteps() {
        XCTAssertEqual(MoneyWeekTrendChart.ticks(top: 566), [0, 250, 500])
        XCTAssertEqual(MoneyWeekTrendChart.ticks(top: 400), [0, 200, 400])
        XCTAssertEqual(MoneyWeekTrendChart.ticks(top: 1200), [0, 500, 1000])
        XCTAssertEqual(MoneyWeekTrendChart.ticks(top: 60), [0, 25, 50])
    }

    func testTheDeckNamesTheMoneyCardsWeek() throws {
        let deck = try DailyDeck.decode(#"""
        {"version": 4, "date": "2026-10-18", "kind": "weekly", "cards": [
          {"id": "money", "type": "week_money", "title": "Your week in money", "color": "ledger", "week_start": "2026-10-12"}]}
        """#)
        let card = try XCTUnwrap(deck.cards.first)
        XCTAssertEqual(card.type, .weekMoney)
        XCTAssertEqual(card.weekStart, "2026-10-12")
        XCTAssertEqual(DeckPalette.of(card), .money)
        XCTAssertFalse(card.takesFeedback)
    }

    func testTheDeckReadsSpendingThroughItsSession() async throws {
        let client = ScriptedDailyDeckClient(workspaces: ["/vault"], names: [], deck: "{}")
        client.files[MoneyPaths.spending] = String(decoding: try MoneyModelsTests.fixture("spending.json"), as: UTF8.self)
        let defaults = UserDefaults(suiteName: "MoneySpendingTests.deck")!
        defaults.removePersistentDomain(forName: "MoneySpendingTests.deck")
        let deck = DailyDeckViewModel(server: URL(string: "https://money-week-tests.invalid")!, client: client,
                                      store: DailyDeckStore(defaults: defaults))
        let before = try await deck.spending()
        XCTAssertNil(before, "no session yet, nothing read")
        await deck.load()
        let spending = try await deck.spending()
        XCTAssertEqual(spending?.week(starting: "2026-10-12")?.headline, "Food carried the week")
        XCTAssertTrue(client.readPaths.contains(MoneyPaths.spending))
    }

    /// Writes the Sunday review's money card as PNGs for manual review, only when `MONEY_RENDERS` names a
    /// folder. Synthetic fixtures only.
    func testRenderWeekMoneyCardForReview() async throws {
        guard let folder = ProcessInfo.processInfo.environment["MONEY_RENDERS"] else {
            throw XCTSkip("Set TEST_RUNNER_MONEY_RENDERS to write review renders")
        }
        UIView.setAnimationsEnabled(false)
        defer { UIView.setAnimationsEnabled(true) }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let spending = try fixture()
        let deck = DailyDeckViewModel(server: URL(string: "https://money-week-tests.invalid")!,
                                      client: ScriptedDailyDeckClient(workspaces: [], names: [], deck: "{}"))
        let cases: [(String, String, UIUserInterfaceStyle, Bool)] = [
            ("oct12-light-revealed", "2026-10-12", .light, true),
            ("oct12-dark-hidden", "2026-10-12", .dark, false),
            ("oct5-light-revealed", "2026-10-05", .light, true),
            ("oct5-dark-revealed", "2026-10-05", .dark, true),
        ]
        for (name, start, style, revealed) in cases {
            let card = try XCTUnwrap(try DailyDeck.decode(#"{"date": "2026-10-18", "kind": "weekly", "cards": [{"id": "money", "type": "week_money", "title": "Your week in money", "week_start": "\#(start)"}]}"#).cards.first)
            let week = spending.week(starting: start)
            try await host({ appeared in
                ScrollView {
                    WeekMoneyCard(card: card, palette: .money, viewModel: deck, week: week, revealed: revealed)
                        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 32)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(DeckPalette.money.paper, in: RoundedRectangle(cornerRadius: HXRadius.xl))
                .padding(12)
                .background(Color.hxCanvas)
                .onAppear(perform: appeared)
            }, size: CGSize(width: 402, height: 1500), style: style) { window in
                try write(window, to: directory.appendingPathComponent("week-money-\(name).png"))
            }
        }
    }

    // MARK: Helpers

    private func loaded(_ client: MockMoneyClient) async throws -> MoneyViewModel {
        let defaults = UserDefaults(suiteName: "MoneySpendingTests")!
        defaults.removePersistentDomain(forName: "MoneySpendingTests")
        let store = DailyDeckStore(defaults: defaults)
        let server = URL(string: "https://money-spending-tests.invalid")!
        store.setWorkspace("/vault", for: server)
        let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 20, hour: 12))!
        let model = MoneyViewModel(server: server, client: client, store: store, now: { noon }, isFixture: true)
        await model.load()
        return model
    }

    private func write(_ window: UIWindow, to url: URL) throws {
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try XCTUnwrap(image.pngData()).write(to: url)
    }

    private func host<Root: View>(_ root: (@escaping () -> Void) -> Root, size: CGSize = CGSize(width: 402, height: 874),
                                  style: UIUserInterfaceStyle = .light, inStack: Bool = true,
                                  _ body: (UIWindow) throws -> Void) async throws {
        let appeared = expectation(description: "Spending appeared")
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = style
        // A sheet brings its own NavigationStack.
        window.rootViewController = inStack
            ? UIHostingController(rootView: AnyView(NavigationStack { root { appeared.fulfill() } }))
            : UIHostingController(rootView: AnyView(root { appeared.fulfill() }))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        await fulfillment(of: [appeared], timeout: 5)
        window.layoutIfNeeded()
        try body(window)
    }
}
