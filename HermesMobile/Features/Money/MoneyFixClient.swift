import Foundation
import SwiftUI

/// How wide a category fix reaches: every charge from a merchant, or one charge.
enum MoneyFixScope: String, Encodable {
    /// Every charge from a merchant, one charge, or money in linked to the charge it pays back.
    case merchant, charge, payback
}

/// The groups a charge can be placed in: the 14 spending groups and "not spending" (a transfer or
/// refund that leaves the totals). Raw values are the keys `spending.json` and the server use.
enum MoneyGroup: String, CaseIterable, Identifiable {
    case home, food, shopping, transport, subscriptions, health, fun, travel, education, kids, gifts, loans, fees, cash
    case notSpending = "not_spending"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .home: "Rent & utilities"
        case .food: "Food & drink"
        case .shopping: "Shopping"
        case .transport: "Getting around"
        case .subscriptions: "Subscriptions"
        case .health: "Health & insurance"
        case .fun: "Fun"
        case .travel: "Travel"
        case .education: "Education"
        case .kids: "Kids & baby"
        case .gifts: "Gifts & giving"
        case .loans: "Loans"
        case .fees: "Fees & interest"
        case .cash: "Cash"
        case .notSpending: "Not spending"
        }
    }

    /// The series color `MoneySeriesDot` draws for this group.
    var color: Color { HermexSeries.color(for: rawValue) }
}

/// `POST /api/money/fix` and `/api/money/fix/remove` on this user's `hermes-webui` fork
/// (`api/vault_money.py`). Nothing changes on screen until the server answers ok; stock servers
/// answer 404, which hides the fix controls.
protocol MoneyFixClient: Sendable {
    /// Saves the fix (in a sub-group of `group` when `sub` names one) and returns how many charges moved.
    func fix(scope: MoneyFixScope, key: String, group: MoneyGroup, sub: String?, name: String) async throws -> Int
    /// Marks money in (`keys`) as paying back the charge `target`, or as not a payback when nil;
    /// returns how many links hold.
    func payback(keys: [String], target: String?, name: String) async throws -> Int
    /// Takes a fix back; false when there was none.
    func remove(scope: MoneyFixScope, key: String) async throws -> Bool
}

private struct MoneyFixRequest: Encodable {
    let scope: MoneyFixScope
    let key: String
    let group: String
    let sub: String?
    let name: String
}

private struct MoneyPaybackRequest: Encodable {
    let keys: [String]
    let target: String?
    let name: String

    enum CodingKeys: String, CodingKey { case keys, target, name }

    /// `target` goes out as null for "not a payback", not left off.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(keys, forKey: .keys)
        try c.encode(target, forKey: .target)
        try c.encode(name, forKey: .name)
    }
}

private struct MoneyFixRemoveRequest: Encodable {
    let scope: MoneyFixScope
    let key: String
}

private struct MoneyFixReply: Decodable {
    var moved: Int?
    var removed: Bool?
    var linked: Int?
}

struct APIClientMoneyFixAdapter: MoneyFixClient {
    let apiClient: APIClient

    func fix(scope: MoneyFixScope, key: String, group: MoneyGroup, sub: String?, name: String) async throws -> Int {
        let reply: MoneyFixReply = try decode(try await apiClient.sendData(
            endpoint: .moneyFix, method: "POST",
            body: MoneyFixRequest(scope: scope, key: key, group: group.rawValue, sub: sub, name: name)))
        return reply.moved ?? 0
    }

    func payback(keys: [String], target: String?, name: String) async throws -> Int {
        let reply: MoneyFixReply = try decode(try await apiClient.sendData(
            endpoint: .moneyPayback, method: "POST", body: MoneyPaybackRequest(keys: keys, target: target, name: name)))
        return reply.linked ?? 0
    }

    func remove(scope: MoneyFixScope, key: String) async throws -> Bool {
        let reply: MoneyFixReply = try decode(try await apiClient.sendData(
            endpoint: .moneyFixRemove, method: "POST", body: MoneyFixRemoveRequest(scope: scope, key: key)))
        return reply.removed ?? false
    }

    private func decode<Value: Decodable>(_ data: Data) throws -> Value {
        do {
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            throw APIError.decoding(underlying: error)
        }
    }
}

#if DEBUG
/// For simulator checks on fixtures: answers as if saved, and saves nothing.
struct FixtureMoneyFixClient: MoneyFixClient {
    var moved = 1

    func fix(scope: MoneyFixScope, key: String, group: MoneyGroup, sub: String?, name: String) async throws -> Int { moved }
    func payback(keys: [String], target: String?, name: String) async throws -> Int { target == nil ? 0 : keys.count }
    func remove(scope: MoneyFixScope, key: String) async throws -> Bool { true }
}
#endif
