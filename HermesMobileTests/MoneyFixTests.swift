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

/// Answers each call as scripted and records what was sent.
final class ScriptedMoneyFixClient: MoneyFixClient, @unchecked Sendable {
    struct Sent { let scope: MoneyFixScope; let key: String; let group: MoneyGroup; let name: String }

    private let lock = NSLock()
    private var _moved = 6
    private var _fixError: Error?
    private var _removeError: Error?
    private var _fixes: [Sent] = []
    private var _removals: [(scope: MoneyFixScope, key: String)] = []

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

    func fix(scope: MoneyFixScope, key: String, group: MoneyGroup, name: String) async throws -> Int {
        try lock.withLock {
            if let _fixError { throw _fixError }
            _fixes.append(Sent(scope: scope, key: key, group: group, name: name))
            return _moved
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
