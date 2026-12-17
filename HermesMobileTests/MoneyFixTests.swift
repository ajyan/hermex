import XCTest
@testable import HermesMobile

/// The Fix group sheet's model over a scripted `MoneyFixClient`: nothing changes until the server
/// answers ok, a save reloads Spending before it says what moved, Undo takes the fix back, and a
/// server without the route (404) hides the controls.
@MainActor
final class MoneyFixTests: XCTestCase {
    private var client: ScriptedMoneyFixClient!
    private var reloads = 0

    override func setUp() {
        super.setUp()
        client = ScriptedMoneyFixClient()
        reloads = 0
    }

    private func makeModel(onReload: @escaping () -> Void = {}) -> MoneyFixModel {
        MoneyFixModel(client: client, reload: { [weak self] in
            self?.reloads += 1
            onReload()
        })
    }

    func testSaveReloadsThenNotes() async {
        var model: MoneyFixModel!
        var noteAtReload: String?? = .none
        model = makeModel { noteAtReload = .some(model.note?.text) }
        client.moved = 6

        let saved = await model.save(scope: .merchant, key: "trader joe's", group: .food, name: "Trader Joe's")

        XCTAssertTrue(saved)
        XCTAssertEqual(reloads, 1)
        XCTAssertEqual(noteAtReload, .some(nil), "the note waits for the reload, so it never names a stale screen")
        XCTAssertEqual(model.note?.text, "Moved 6 charges to Food & drink")
        XCTAssertEqual(model.note?.scope, .merchant)
        XCTAssertEqual(model.note?.key, "trader joe's")
        XCTAssertNil(model.error)
        XCTAssertFalse(model.unsupported)
    }

    func testOnlyAFixTheServerTookCountsAsLanded() async {
        let model = makeModel()
        client.fixError = URLError(.timedOut)
        _ = await model.save(scope: .merchant, key: "corner cafe", group: .food, name: "Corner Cafe")
        XCTAssertEqual(model.landedFixes, 0, "a failed save lands nothing")

        client.fixError = nil
        _ = await model.save(scope: .merchant, key: "corner cafe", group: .food, name: "Corner Cafe")
        XCTAssertEqual(model.landedFixes, 1)

        await model.undo()
        XCTAssertEqual(model.landedFixes, 1, "taking a fix back plays nothing")
    }

    func testFailureKeepsSheetAndChangesNothing() async {
        let model = makeModel()
        client.fixError = URLError(.timedOut)

        let saved = await model.save(scope: .merchant, key: "corner cafe", group: .food, name: "Corner Cafe")

        XCTAssertFalse(saved, "a failed save keeps the sheet open")
        XCTAssertEqual(reloads, 0)
        XCTAssertNil(model.note)
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.unsupported)
    }

    func testUndoCallsRemoveAndReloads() async {
        let model = makeModel()
        _ = await model.save(scope: .merchant, key: "trader joe's", group: .food, name: "Trader Joe's")

        await model.undo()

        XCTAssertEqual(client.removals.map(\.scope), [.merchant])
        XCTAssertEqual(client.removals.map(\.key), ["trader joe's"])
        XCTAssertEqual(reloads, 2)
        XCTAssertNil(model.note)
        XCTAssertNil(model.undoError)
    }

    func testAFailedUndoKeepsTheOffer() async {
        let model = makeModel()
        _ = await model.save(scope: .merchant, key: "trader joe's", group: .food, name: "Trader Joe's")
        client.removeError = URLError(.timedOut)

        await model.undo()

        XCTAssertEqual(reloads, 1)
        XCTAssertEqual(model.note?.key, "trader joe's", "Undo stays on offer to try again")
        XCTAssertNotNil(model.undoError)
    }

    func testANotFoundUndoKeepsTheNoteWithTheReason() async {
        let model = makeModel()
        _ = await model.save(scope: .merchant, key: "trader joe's", group: .food, name: "Trader Joe's")
        client.removeError = APIError.http(statusCode: 404, body: nil)

        await model.undo()

        XCTAssertEqual(model.note?.key, "trader joe's", "the note stays so the failure is seen")
        XCTAssertEqual(model.undoError, "This server can't save fixes.")
        XCTAssertTrue(model.unsupported)
        XCTAssertEqual(reloads, 1)
    }

    func testIncomeIsNotFixable() throws {
        func row(_ amount: Double, _ group: String) throws -> MoneySpending.Transaction {
            try JSONDecoder().decode(MoneySpending.Transaction.self, from: JSONSerialization.data(withJSONObject: [
                "id": "fx-chk:1", "day": "2026-10-14", "name": "Payroll", "amount": amount, "group": group,
            ]))
        }
        XCTAssertFalse(MoneyFixModel.isFixable(try row(2400, "income")))
        XCTAssertTrue(MoneyFixModel.isFixable(try row(-42, "food")))
        XCTAssertTrue(MoneyFixModel.isFixable(try row(12.5, "food")), "a refund can still be fixed")
        XCTAssertTrue(MoneyFixModel.isFixable(try row(-20, "income")))

        // A charge row's tap and its Change group… menu share one gate: a screen that offers fixes
        // and a charge that isn't income.
        var opened = 0
        XCTAssertNil(MoneyTransactionRow.fixAction(nil, for: try row(-42, "food")), "no fixes on this server or file")
        XCTAssertNil(MoneyTransactionRow.fixAction({ opened += 1 }, for: try row(2400, "income")))
        MoneyTransactionRow.fixAction({ opened += 1 }, for: try row(-42, "food"))?()
        XCTAssertEqual(opened, 1)
    }

    func testNotFoundHidesFixControls() async {
        let model = makeModel()
        client.fixError = APIError.http(statusCode: 404, body: nil)

        let saved = await model.save(scope: .merchant, key: "corner cafe", group: .food, name: "Corner Cafe")

        XCTAssertFalse(saved, "the sheet stays open to say why")
        XCTAssertTrue(model.unsupported)
        XCTAssertEqual(model.error, "This server can't save fixes.")
        XCTAssertEqual(reloads, 0)
        XCTAssertNil(model.note)
    }

    func testChargeScopeSendsChargeId() async {
        let model = makeModel()
        client.moved = 1

        _ = await model.save(scope: .charge, key: "fx-card:fx0255", group: .notSpending, name: "Uber Trip")

        XCTAssertEqual(client.fixes.count, 1)
        XCTAssertEqual(client.fixes.first?.scope, .charge)
        XCTAssertEqual(client.fixes.first?.key, "fx-card:fx0255")
        XCTAssertEqual(client.fixes.first?.group, .notSpending)
        XCTAssertEqual(client.fixes.first?.name, "Uber Trip")
        XCTAssertEqual(model.note?.text, "Moved 1 charge to Not spending")
    }

    func testRemovingAFixReloadsWithoutANote() async {
        let model = makeModel()

        let removed = await model.remove(scope: .charge, key: "fx-card:fx0255")

        XCTAssertTrue(removed)
        XCTAssertEqual(client.removals.map(\.key), ["fx-card:fx0255"])
        XCTAssertEqual(reloads, 1)
        XCTAssertNil(model.note)
        XCTAssertNil(model.error)
    }

    func testAFailedRemoveChangesNothing() async {
        let model = makeModel()
        client.removeError = URLError(.timedOut)

        let removed = await model.remove(scope: .charge, key: "fx-card:fx0255")

        XCTAssertFalse(removed)
        XCTAssertEqual(reloads, 0)
        XCTAssertNotNil(model.error)
    }

    // MARK: What the sheet offers

    private func spending(fixes: [[String: Any]] = []) throws -> MoneySpending {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: MoneyModelsTests.fixture("spending.json")) as? [String: Any])
        object["fixes"] = fixes
        return try MoneySpending.decode(JSONSerialization.data(withJSONObject: object))
    }

    func testMoveAllCountsTheMerchantsChargesInTheFile() throws {
        let s = try spending()
        let row = try XCTUnwrap(s.transactions.first { $0.merchant == "trader joe's" })
        XCTAssertEqual(MoneyFixModel.merchantCount(row, in: s), s.transactions.filter { $0.merchant == "trader joe's" }.count)
        XCTAssertGreaterThan(MoneyFixModel.merchantCount(row, in: s), 1)
    }

    func testAChargeOrMerchantFixIsFound() throws {
        let row = try XCTUnwrap(try spending().transactions.first { $0.merchant == "trader joe's" })
        XCTAssertNil(MoneyFixModel.fix(for: row, in: try spending()))

        let merchant = try spending(fixes: [["scope": "merchant", "key": "trader joe's", "name": "Trader Joe's", "group": "food", "count": 18]])
        XCTAssertEqual(MoneyFixModel.fix(for: row, in: merchant)?.scope, "merchant")

        let both = try spending(fixes: [
            ["scope": "merchant", "key": "trader joe's", "name": "Trader Joe's", "group": "food", "count": 18],
            ["scope": "charge", "key": row.id, "name": row.name, "group": "not_spending", "count": 1],
        ])
        XCTAssertEqual(MoneyFixModel.fix(for: row, in: both)?.scope, "charge", "the charge's own fix wins, as it does on the server")
    }

    func testAChargeUnderAMerchantFixCanStillMoveAlone() async throws {
        let row = try XCTUnwrap(try spending().transactions.first { $0.merchant == "trader joe's" })
        let merchant = try spending(fixes: [["scope": "merchant", "key": "trader joe's", "name": "Trader Joe's", "group": "food", "count": 18]])
        let fix = try XCTUnwrap(MoneyFixModel.fix(for: row, in: merchant))
        XCTAssertTrue(MoneyFixModel.canMoveAlone(under: fix), "Just this one… sits beside Remove under a merchant fix")

        let model = makeModel()
        client.moved = 1
        let saved = await model.save(scope: .charge, key: row.id, group: .shopping, name: row.name)

        XCTAssertTrue(saved)
        XCTAssertEqual(client.fixes.first?.scope, .charge)
        XCTAssertEqual(client.fixes.first?.key, row.id)
        XCTAssertTrue(client.removals.isEmpty, "the merchant fix stays")
        XCTAssertEqual(model.note?.text, "Moved 1 charge to Shopping")

        let charge = try spending(fixes: [["scope": "charge", "key": row.id, "name": row.name, "group": "shopping", "count": 1]])
        XCTAssertFalse(MoneyFixModel.canMoveAlone(under: try XCTUnwrap(MoneyFixModel.fix(for: row, in: charge))))
    }

    // MARK: Needs a group

    private func spending(unplaced count: Int, suggest: [Int: String] = [:]) throws -> MoneySpending {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: MoneyModelsTests.fixture("spending.json")) as? [String: Any])
        object["unplaced"] = (0..<count).map { index in
            ["key": "merchant \(index)", "name": "Merchant \(index)", "description": "SQ *MERCHANT \(index)",
             "count": 1, "txns": ["fx-card:q\(index)"]].merging(suggest[index].map { ["suggest": $0] } ?? [:]) { $1 } as [String: Any]
        }
        return try MoneySpending.decode(JSONSerialization.data(withJSONObject: object))
    }

    func testQueueSuggestionIsAHintNotAPick() throws {
        let merchants = try spending(unplaced: 3, suggest: [0: "food", 1: "groceries"]).unplaced
        XCTAssertEqual(merchants[0].suggest, .food)
        XCTAssertNil(merchants[1].suggest, "a group the app doesn't know reads as no suggestion")
        XCTAssertNil(merchants[2].suggest)

        var queue = MoneyFixQueue(merchants: merchants)
        XCTAssertEqual(queue.suggested, .food)
        XCTAssertNil(queue.placement, "a suggestion is never drawn picked: one tap saves a rule")
        let picker = MoneyGroupPicker(groups: MoneyGroup.allCases, picked: queue.placement, suggested: queue.suggested) { _ in }
        XCTAssertFalse(picker.isSelected(.food))
        XCTAssertEqual(picker.ordered.first, .food, "the suggestion leads the choices")
        XCTAssertEqual(picker.ordered.count, MoneyGroup.allCases.count)
        XCTAssertEqual(MoneyGroupPicker(groups: MoneyGroup.allCases, picked: nil) { _ in }.ordered, MoneyGroup.allCases)
        XCTAssertEqual(queue.index, 0, "and nothing is placed until a tap")
        XCTAssertEqual(queue.skipped, 0)
        queue.skip()
        XCTAssertNil(queue.suggested)
        queue.placed(.food)
        queue.placed(.food)
        XCTAssertNil(queue.suggested, "the end has none")
    }

    func testQueueStepsAndSkips() throws {
        let merchants = try spending(unplaced: 3).unplaced
        var queue = MoneyFixQueue(merchants: merchants)
        XCTAssertEqual(queue.index, 0)
        XCTAssertEqual(queue.current?.key, "merchant 0")
        XCTAssertEqual(queue.left, 3)
        XCTAssertFalse(queue.isDone)

        queue.placed(.food)
        queue.skip()
        XCTAssertEqual(queue.index, 2)
        XCTAssertEqual(queue.current?.key, "merchant 2")
        XCTAssertEqual(queue.left, 1)
        XCTAssertEqual(queue.position, "3 of 3")

        queue.placed(.shopping)
        XCTAssertTrue(queue.isDone)
        XCTAssertNil(queue.current)
        XCTAssertEqual(queue.skipped, 1)
        XCTAssertEqual(queue.endTitle, "Done for now", "a skipped merchant isn't placed, so the end never says it is")
        XCTAssertEqual(queue.endDetail, "1 skipped, still in Needs a group.")

        queue.skip()
        XCTAssertEqual(queue.index, 3, "stepping past the end does nothing")
    }

    func testQueueDoneWhenEmpty() throws {
        let queue = MoneyFixQueue(merchants: [])
        XCTAssertTrue(queue.isDone)
        XCTAssertNil(queue.current)
        XCTAssertEqual(queue.endTitle, "All placed")

        var placedAll = MoneyFixQueue(merchants: try spending(unplaced: 1).unplaced)
        placedAll.placed(.food)
        XCTAssertTrue(placedAll.isDone)
        XCTAssertEqual(placedAll.endTitle, "All placed")
        XCTAssertEqual(placedAll.endDetail, "1 merchant placed. Its new charges follow.")
        XCTAssertNil(queue.endDetail, "an empty queue says nothing more")
        XCTAssertEqual(queue.endPips, [])
    }

    func testTheEndShowsPlacedAndSkippedAsPips() throws {
        var queue = MoneyFixQueue(merchants: try spending(unplaced: 3).unplaced)
        queue.skip()
        queue.placed(.food)
        queue.placed(.fun)
        XCTAssertEqual(queue.endPips, [true, true, false], "placed first, filled; skipped after, hollow")
        XCTAssertEqual(queue.endDetail, "1 skipped, still in Needs a group.")
        XCTAssertEqual(queue.endSpoken, "2 placed, 1 skipped")

        var all = MoneyFixQueue(merchants: try spending(unplaced: 2).unplaced)
        all.placed(.food)
        all.placed(.food)
        XCTAssertEqual(all.endPips, [true, true])
        XCTAssertEqual(all.endDetail, "2 merchants placed. Their new charges follow.")
        XCTAssertEqual(all.endSpoken, "2 placed")
    }

    func testFixSheetFitsItsHeightToItsContent() {
        XCTAssertNil(MoneyFixSheet.fittedHeight(content: 337, top: 0, bottom: 0, container: 0), "Nothing to fit before a real layout")
        XCTAssertEqual(MoneyFixSheet.fittedHeight(content: 337, top: 116, bottom: 168.4, container: 589.6), 622,
                       "The content plus the bar above and the pinned actions below, whatever the sheet's height now")
    }

    func testPipsCapAtTenWithOverflow() {
        XCTAssertEqual(MoneyFixQueue.pips(14).shown, 10)
        XCTAssertEqual(MoneyFixQueue.pips(14).overflow, "+4")
        XCTAssertEqual(MoneyFixQueue.pips(10).shown, 10)
        XCTAssertNil(MoneyFixQueue.pips(10).overflow)
        XCTAssertEqual(MoneyFixQueue.pips(3).shown, 3)
        XCTAssertEqual(MoneyFixQueue.leftCaption(3), "3 left")
        XCTAssertEqual(MoneyFixQueue.spoken(3), "3 merchants need a group")
        XCTAssertEqual(MoneyFixQueue.spoken(1), "1 merchant needs a group")
    }

    func testPlacingAMerchantSavesItsMerchantFixWithAnUndoNote() async throws {
        let file = try spending(unplaced: 1)
        let merchant = try XCTUnwrap(file.unplaced.first)
        let model = makeModel()
        client.moved = 1

        let placed = await model.place(merchant, in: .food, spending: file)

        XCTAssertTrue(placed)
        XCTAssertEqual(client.fixes.first?.scope, .merchant)
        XCTAssertEqual(client.fixes.first?.key, "merchant 0")
        XCTAssertEqual(client.fixes.first?.name, "Merchant 0")
        XCTAssertEqual(client.fixes.first?.group, .food)
        XCTAssertEqual(reloads, 1)
        XCTAssertEqual(model.note?.text, "Placed Merchant 0 in Food & drink")
        XCTAssertEqual(model.note?.scope, .merchant)
        XCTAssertEqual(model.note?.key, "merchant 0")

        client.fixError = URLError(.timedOut)
        let failed = await model.place(merchant, in: .notSpending, spending: file)
        XCTAssertFalse(failed, "a failed save stays on that merchant")
        XCTAssertNotNil(model.error)
        XCTAssertEqual(reloads, 1)
    }

    func testUndoInTheQueueTakesTheFixBackAndReturnsToTheMerchant() async throws {
        let file = try spending(unplaced: 3)
        let merchants = file.unplaced
        var queue = MoneyFixQueue(merchants: merchants)
        let model = makeModel()
        XCTAssertFalse(queue.contains("merchant 0"), "a note from before the queue isn't the queue's to undo")

        _ = await model.place(merchants[0], in: .food, spending: file)
        queue.placed(.food)
        XCTAssertEqual(queue.index, 1)
        XCTAssertTrue(queue.contains("merchant 0"))
        queue.skip()

        let undone = await model.undo()
        XCTAssertTrue(undone)
        queue.undone("merchant 0")

        XCTAssertEqual(client.removals.map(\.scope), [.merchant])
        XCTAssertEqual(client.removals.map(\.key), ["merchant 0"])
        XCTAssertNil(model.note)
        XCTAssertEqual(queue.index, 0, "back on the merchant it took back")
        XCTAssertNil(queue.placement, "unplaced again")
        XCTAssertFalse(queue.contains("merchant 0"))
        XCTAssertEqual(queue.skipped, 0)

        client.removeError = URLError(.timedOut)
        _ = await model.place(merchants[0], in: .food, spending: file)
        let failed = await model.undo()
        XCTAssertFalse(failed, "a failed Undo leaves the queue where it is")
    }

    func testQueueBackStepsWithoutSaving() throws {
        var queue = MoneyFixQueue(merchants: try spending(unplaced: 3).unplaced)
        XCTAssertFalse(queue.canGoBack)
        queue.back()
        XCTAssertEqual(queue.index, 0, "nothing before the first")

        queue.placed(.food)
        queue.skip()
        XCTAssertEqual(queue.skipped, 1)
        XCTAssertTrue(queue.canGoBack)

        queue.back()
        XCTAssertEqual(queue.current?.key, "merchant 1")
        XCTAssertEqual(queue.skipped, 0, "a merchant stepped back to isn't skipped yet")
        XCTAssertNil(queue.placement)
        queue.back()
        XCTAssertEqual(queue.current?.key, "merchant 0")
        XCTAssertEqual(queue.placement, .food, "a placed merchant shows the group it went to, saved")
        XCTAssertEqual(queue.position, "1 of 3")
        XCTAssertTrue(client.fixes.isEmpty, "Back saves nothing")
        XCTAssertTrue(client.removals.isEmpty)
    }

    func testTheMerchantActionSaysItIsARule() {
        XCTAssertEqual(MoneyFixModel.alwaysTitle("Corner Cafe", in: nil), "Always put Corner Cafe here")
        XCTAssertEqual(MoneyFixModel.alwaysTitle("Corner Cafe", in: .food), "Always put Corner Cafe in Food & drink")
        XCTAssertEqual(MoneyFixModel.alwaysCaption(16), "16 charges so far, and new ones")
        XCTAssertEqual(MoneyFixModel.alwaysCaption(1), "1 charge so far, and new ones")
    }

    // MARK: Your fixes

    func testYourFixesRemoveCallsUndo() async throws {
        let fixes = try XCTUnwrap(try spending(fixes: [
            ["scope": "merchant", "key": "trader joe's", "name": "Trader Joe's", "group": "food", "count": 6],
            ["scope": "charge", "key": "fx-card:fx0255", "name": "Uber Trip", "group": "not_spending", "count": 1],
        ]).fixes)
        XCTAssertEqual(MoneyYourFixes.title(fixes[0]), "Trader Joe's → Food & drink")
        XCTAssertEqual(MoneyYourFixes.detail(fixes[0]), "6 charges")
        XCTAssertEqual(MoneyYourFixes.title(fixes[1]), "Uber Trip → Not spending")
        XCTAssertEqual(MoneyYourFixes.detail(fixes[1]), "Just this charge")
        let dated = try XCTUnwrap(try spending(fixes: [
            ["scope": "charge", "key": "fx-card:fx0255", "name": "Uber Trip", "group": "fun", "count": 1,
             "day": "2026-10-14"],
            ["scope": "charge", "key": "fx-card:fx0256", "name": "Uber Trip", "group": "fun", "count": 1, "day": 7],
        ]).fixes)
        XCTAssertEqual(dated.count, 2, "a bad day decodes as none, never drops the fix")
        XCTAssertEqual(MoneyYourFixes.detail(dated[0]), "Just this charge · Oct 14")
        XCTAssertEqual(MoneyYourFixes.detail(dated[1]), "Just this charge")
        let model = makeModel()

        let removed = await MoneyYourFixes.remove(at: IndexSet(integer: 1), of: fixes, with: model)

        XCTAssertTrue(removed)
        XCTAssertEqual(client.removals.map(\.scope), [.charge])
        XCTAssertEqual(client.removals.map(\.key), ["fx-card:fx0255"])
        XCTAssertEqual(reloads, 1)

        client.removeError = URLError(.timedOut)
        let failed = await MoneyYourFixes.remove(at: IndexSet(integer: 0), of: fixes, with: model)
        XCTAssertFalse(failed)
        XCTAssertNotNil(model.error, "a failed remove says why on the list")
        XCTAssertEqual(reloads, 1)
    }

    // MARK: Reloading Spending

    func testReloadSpendingReadsOnlySpendingAndKeepsItOnFailure() async throws {
        let data = try MockMoneyClient.withFixtures()
        let defaults = UserDefaults(suiteName: "MoneyFixTests")!
        defaults.removePersistentDomain(forName: "MoneyFixTests")
        let store = DailyDeckStore(defaults: defaults)
        store.setWorkspace("/vault", for: URL(string: "https://money-fix.example")!)
        let model = MoneyViewModel(server: URL(string: "https://money-fix.example")!, client: data, store: store,
                                   fixClient: client)
        await model.load()
        let read = try XCTUnwrap(model.spending)
        let before = data.readPaths.count

        await model.reloadSpending()
        XCTAssertEqual(Array(data.readPaths.dropFirst(before)), [MoneyPaths.spending])
        XCTAssertEqual(model.spending, read)

        data.files[MoneyPaths.spending] = "{ not json"
        await model.reloadSpending()
        XCTAssertEqual(model.spending, read, "a failed reload keeps the last spending")
        XCTAssertNotNil(model.spendingError)
    }
}

extension MoneyFixTests {
    /// The app's fixture with the groups, sub-groups and paybacks rows (`money_fixture.py --extras`).
    private func fixture() throws -> MoneySpending {
        try MoneySpending.decode(MoneyModelsTests.fixture("spending-groups.json"))
    }

    private func row(_ file: MoneySpending, _ description: String) throws -> MoneySpending.Transaction {
        try XCTUnwrap(file.transactions.first { $0.description == description }, description)
    }

    func testFixtureCarriesGroupsSubGroupsGuessesAndPaybacks() throws {
        let file = try fixture()
        XCTAssertTrue(Set(file.groups.map(\.key)).isSuperset(of: ["education", "kids", "gifts", "not_spending"]))
        XCTAssertEqual(file.subs(for: .food).map(\.key), ["groceries", "restaurants", "coffee", "delivery", "bars"])
        XCTAssertEqual(file.subName(group: "food", sub: "coffee"), "Coffee")
        XCTAssertNil(file.subName(group: "food", sub: nil))
        let food = try XCTUnwrap(file.month?.categories.first { $0.key == "food" })
        XCTAssertEqual(food.subs.reduce(0) { $0 + $1.amount }, food.amount, accuracy: 0.01)
        XCTAssertEqual(file.guessed.map(\.key), ["kawa shop nyc"])
        XCTAssertEqual(Set(file.paybacks.map(\.name)), ["Venmo Cashout", "Zelle Sam"])
        let alamo = try row(file, "ALAMO DRAFTHOUSE BKLYN")
        XCTAssertEqual(alamo.paidBack, 32)
        XCTAssertEqual(file.paidBack(by: alamo.id).count, 1)
        XCTAssertEqual(file.month?.paidBack, 32)
        let venmo = try XCTUnwrap(file.unplaced.first { $0.scope == .charge })
        XCTAssertEqual(venmo.amount, -45)
        XCTAssertEqual(venmo.day, "2026-10-09")
    }

    func testOpenPaymentsForAChargeAreAfterItAndNoBigger() throws {
        let file = try fixture()
        let alamo = try row(file, "ALAMO DRAFTHOUSE BKLYN")
        XCTAssertEqual(Set(file.openPaybacks(for: alamo).map(\.day)), ["2026-10-13", "2026-10-16"])
        let course = try row(file, "UDEMY ONLINE COURSE")  // $24.99 on Oct 5: the $32 Venmo is bigger
        XCTAssertEqual(file.openPaybacks(for: course).map(\.day), ["2026-10-16"])
        let venmoIn = try XCTUnwrap(file.transactions.first { $0.id == file.paybacks.first?.id })
        XCTAssertTrue(file.openPaybacks(for: venmoIn).isEmpty, "money in pays nothing back to itself")
    }

    func testASaveCanNameASubGroup() async {
        let model = makeModel()
        client.moved = 2
        let saved = await model.save(scope: .merchant, key: "kawa shop nyc", group: .food,
                                     sub: .init(key: "coffee", name: "Coffee"), name: "Kawa Shop Nyc")
        XCTAssertTrue(saved)
        XCTAssertEqual(client.fixes.first?.sub, "coffee")
        XCTAssertEqual(model.note?.text, "Moved 2 charges to Food & drink · Coffee")
        XCTAssertEqual(MoneyFixModel.alwaysTitle("Kawa", in: .food, sub: .init(key: "coffee", name: "Coffee")),
                       "Always put Kawa in Food & drink · Coffee")
    }

    func testLinkingSeveralPaymentsUndoesThemAll() async throws {
        let file = try fixture()
        let alamo = try row(file, "ALAMO DRAFTHOUSE BKLYN")
        let model = makeModel()
        let linked = await model.link(["in-1", "in-2"], to: alamo, name: "Venmo")
        XCTAssertTrue(linked)
        XCTAssertEqual(client.links.first?.keys, ["in-1", "in-2"])
        XCTAssertEqual(client.links.first?.target, alamo.id)
        XCTAssertEqual(reloads, 1)
        XCTAssertEqual(model.note?.text, "Marked 2 payments as paying back Alamo Drafthouse Bklyn")
        XCTAssertEqual(model.note?.scope, .payback)

        let undone = await model.undo()
        XCTAssertTrue(undone)
        XCTAssertEqual(client.removals.map(\.key), ["in-1", "in-2"])
        XCTAssertEqual(Set(client.removals.map(\.scope)), [.payback])
    }

    func testNotAPaybackSendsNoCharge() async {
        let model = makeModel()
        _ = await model.link(["in-1"], to: nil, name: "Zelle")
        XCTAssertEqual(client.links.first?.keys, ["in-1"])
        XCTAssertNil(client.links.first?.target)
        XCTAssertEqual(model.note?.text, "Marked as not a payback")
    }

    func testTheQueuePlacesAVenmoChargeAloneAndTakesTheSuggestedSubGroup() async throws {
        let file = try fixture()
        let model = makeModel()
        let venmo = try XCTUnwrap(file.unplaced.first { $0.scope == .charge })
        _ = await model.place(venmo, in: .gifts, spending: file)
        XCTAssertEqual(client.fixes.last?.scope, .charge)
        XCTAssertEqual(client.fixes.last?.key, venmo.key)

        let luna = try XCTUnwrap(file.unplaced.first { $0.key == "luna atelier" })
        XCTAssertEqual(luna.suggest, .shopping)
        XCTAssertEqual(luna.suggestSub, "clothes")
        _ = await model.place(luna, in: .shopping, spending: file)
        XCTAssertEqual(client.fixes.last?.sub, "clothes")
        XCTAssertEqual(model.note?.text, "Placed Luna Atelier in Shopping · Clothes")
        _ = await model.place(luna, in: .fun, spending: file)
        XCTAssertNil(client.fixes.last?.sub, "another group doesn't take the suggested sub-group")
    }

    func testYourFixesNamesPaybacks() throws {
        let file = try fixture()
        let payback = try XCTUnwrap(file.fixes?.first { $0.scope == "payback" })
        XCTAssertEqual(MoneyYourFixes.title(payback), "Venmo → pays back Alamo Drafthouse Bklyn")
        XCTAssertEqual(MoneyYourFixes.detail(payback), "Payment in · Oct 12")
    }
}

/// Answers each call as scripted and records what was sent.
final class ScriptedMoneyFixClient: MoneyFixClient, @unchecked Sendable {
    struct Sent { let scope: MoneyFixScope; let key: String; let group: MoneyGroup; var sub: String? = nil; let name: String }
    struct Linked { let keys: [String]; let target: String? }

    private let lock = NSLock()
    private var _moved = 6
    private var _fixError: Error?
    private var _removeError: Error?
    private var _fixes: [Sent] = []
    private var _removals: [(scope: MoneyFixScope, key: String)] = []
    private var _links: [Linked] = []

    var moved: Int {
        get { lock.withLock { _moved } }
        set { lock.withLock { _moved = newValue } }
    }
    var fixError: Error? {
        get { lock.withLock { _fixError } }
        set { lock.withLock { _fixError = newValue } }
    }
    var removeError: Error? {
        get { lock.withLock { _removeError } }
        set { lock.withLock { _removeError = newValue } }
    }
    var fixes: [Sent] { lock.withLock { _fixes } }
    var removals: [(scope: MoneyFixScope, key: String)] { lock.withLock { _removals } }
    var links: [Linked] { lock.withLock { _links } }

    func fix(scope: MoneyFixScope, key: String, group: MoneyGroup, sub: String?, name: String) async throws -> Int {
        try lock.withLock {
            if let _fixError { throw _fixError }
            _fixes.append(Sent(scope: scope, key: key, group: group, sub: sub, name: name))
            return _moved
        }
    }

    func payback(keys: [String], target: String?, name: String) async throws -> Int {
        try lock.withLock {
            if let _fixError { throw _fixError }
            _links.append(Linked(keys: keys, target: target))
            return target == nil ? 0 : keys.count
        }
    }

    func remove(scope: MoneyFixScope, key: String) async throws -> Bool {
        try lock.withLock {
            if let _removeError { throw _removeError }
            _removals.append((scope, key))
            return true
        }
    }
}
