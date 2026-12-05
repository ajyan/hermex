import Foundation

/// `finance/data/money/spending.json`, written in the vault by `finance/sync/money_spending.py`
/// in the same run as the snapshot: this month by category against the usual, payday, what's
/// due, what looks off, money in and out, interest, each month back to twelve and the year so far
/// (`MoneySpendingHistory.swift`). Every field is optional on the wire.
struct MoneySpending: Decodable, Equatable {
    var asOf: Date?
    var historyStart: String?
    var month: Month?
    var payday: Payday?
    var due: [Due] = []
    var flags: [Flag] = []
    var cashFlow: [CashFlowMonth] = []
    var weeks: [Week] = []
    var interest: Interest?
    var accounts: [Account] = []
    var transactions: [Transaction] = [] {
        didSet { byID = Self.index(transactions) }
    }
    /// Each month the log covers, newest first. Empty in a file from before months were written.
    var months: [MonthDetail] = []
    var year: Year?
    /// The last weeks, newest first, for the Sunday review's money card (`MoneySpendingWeek.swift`).
    var weekDetails: [WeekDetail] = []
    /// The category fixes saved on the server; nil in a file from before fixes, which hides the controls.
    var fixes: [Fix]?
    /// Merchants no rule could place, with the charges behind each, and Venmo charges one by one.
    var unplaced: [Unplaced] = []
    /// Merchants the local model placed on its own, for a look.
    var guessed: [Guessed] = []
    /// Money in by Venmo or Zelle not yet matched to a charge it pays back.
    var paybacks: [Payback] = []
    /// The groups a fix can name, each with its sub-groups; empty in an older file.
    var groups: [GroupInfo] = []
    private var byID: [String: Transaction] = [:]

    enum CodingKeys: String, CodingKey {
        case asOf, historyStart, month, payday, due, flags, cashFlow, weeks, interest, accounts, transactions, months, year, weekDetails, fixes, unplaced, guessed, paybacks, groups
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        asOf = (try? c.decodeIfPresent(String.self, forKey: .asOf)).flatMap { $0 }.flatMap(MoneyDates.timestamp)
        historyStart = try? c.decodeIfPresent(String.self, forKey: .historyStart)
        month = try? c.decodeIfPresent(Month.self, forKey: .month)
        payday = try? c.decodeIfPresent(Payday.self, forKey: .payday)
        due = c.lossyArray(Due.self, .due)
        flags = c.lossyArray(Flag.self, .flags)
        cashFlow = c.lossyArray(CashFlowMonth.self, .cashFlow)
        weeks = c.lossyArray(Week.self, .weeks)
        interest = try? c.decodeIfPresent(Interest.self, forKey: .interest)
        accounts = c.lossyArray(Account.self, .accounts)
        transactions = c.lossyArray(Transaction.self, .transactions)
        byID = Self.index(transactions)
        months = c.lossyArray(MonthDetail.self, .months)
        year = try? c.decodeIfPresent(Year.self, forKey: .year)
        weekDetails = c.lossyArray(WeekDetail.self, .weekDetails)
        fixes = (try? c.decodeIfPresent([MoneyLossyElement<Fix>].self, forKey: .fixes)).flatMap { $0 }?.compactMap(\.value)
        unplaced = c.lossyArray(Unplaced.self, .unplaced)
        guessed = c.lossyArray(Guessed.self, .guessed)
        paybacks = c.lossyArray(Payback.self, .paybacks)
        groups = c.lossyArray(GroupInfo.self, .groups)
    }

    /// A group's sub-groups as the file lists them; none in an older file.
    func subs(for group: MoneyGroup) -> [GroupInfo.Sub] {
        groups.first { $0.key == group.rawValue }?.subs ?? []
    }

    /// "Coffee" for food/coffee; nil without a sub-group.
    func subName(group: String?, sub: String?) -> String? {
        guard let sub else { return nil }
        return groups.first { $0.key == group }?.subs.first { $0.key == sub }?.name
    }

    /// The money in linked to a charge, oldest first.
    func paidBack(by charge: String) -> [Transaction] {
        transactions.filter { $0.paysBack == charge }.sorted { $0.day < $1.day }
    }

    /// Money in not yet matched that could pay back `charge`: on or after its day, within the 60 days
    /// the vault looks, and no bigger than the charge.
    func openPaybacks(for charge: Transaction) -> [Payback] {
        guard charge.amount < 0, let start = Self.dayFormat.date(from: charge.day),
              let last = Calendar(identifier: .gregorian).date(byAdding: .day, value: 60, to: start) else { return [] }
        let end = Self.dayFormat.string(from: last)
        // "2026-10-12" strings sort as days do.
        return paybacks.filter { $0.day >= charge.day && $0.day <= end && $0.amount <= -charge.amount * 1.02 }
    }

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Whether the vault writes fixes, so the screen can offer them.
    var canFix: Bool { fixes != nil }

    private static func index(_ rows: [Transaction]) -> [String: Transaction] {
        Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    static func decode(_ data: Data) throws -> MoneySpending {
        try MoneyDates.decoder.decode(MoneySpending.self, from: data)
    }

    func account(_ id: String?) -> Account? { accounts.first { $0.id == id } }

    /// The transactions behind a number, newest first, in the order the ids are listed.
    func transactions(_ ids: [String]) -> [Transaction] {
        ids.compactMap { byID[$0] }
    }

    /// The months to step through: `months`, or this month alone from an older file.
    var monthDetails: [MonthDetail] {
        if !months.isEmpty { return months }
        return month.map { [MonthDetail(current: $0)] } ?? []
    }

    struct Month: Decodable, Equatable {
        var start = ""
        var end = ""
        var spent = 0.0
        var income = 0.0
        var usual: Usual?
        var categories: [Category] = []
        /// Money in this month linked to the charges it pays back, already taken off `spent`.
        var paidBack = 0.0

        enum CodingKeys: String, CodingKey { case start, end, spent, income, usual, categories, paidBack }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            start = (try? c.decodeIfPresent(String.self, forKey: .start)) ?? ""
            end = (try? c.decodeIfPresent(String.self, forKey: .end)) ?? ""
            spent = (try? c.decodeIfPresent(Double.self, forKey: .spent)) ?? 0
            income = (try? c.decodeIfPresent(Double.self, forKey: .income)) ?? 0
            usual = try? c.decodeIfPresent(Usual.self, forKey: .usual)
            categories = c.lossyArray(Category.self, .categories)
            paidBack = (try? c.decodeIfPresent(Double.self, forKey: .paidBack)) ?? 0
        }
    }

    struct Usual: Decodable, Equatable {
        var spent: Double
        var months: Int
        /// The whole earlier months a finished month is compared with ("2026-07" to "2026-09").
        var from: String?
        var to: String?
    }

    struct Category: Decodable, Equatable, Identifiable {
        let key: String
        var name: String
        var amount: Double
        /// Nil until the log covers a full earlier month.
        var usual: Double?
        var count: Int
        var txns: [String]
        /// The group's spending by sub-group, biggest first, "Other" (no key) last; empty for a
        /// group without sub-groups or an older file.
        var subs: [SubTotal] = []
        var id: String { key }

        enum CodingKeys: String, CodingKey { case key, name, amount, usual, count, txns, subs }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decode(String.self, forKey: .key)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? key.capitalized
            amount = (try? c.decodeIfPresent(Double.self, forKey: .amount)) ?? 0
            usual = try? c.decodeIfPresent(Double.self, forKey: .usual)
            count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
            txns = (try? c.decodeIfPresent([String].self, forKey: .txns)) ?? []
            subs = c.lossyArray(SubTotal.self, .subs)
        }
    }

    struct SubTotal: Decodable, Equatable, Identifiable {
        /// Nil for the group's "Other": charges with no sub-group.
        var key: String?
        var name: String
        var amount: Double
        var count: Int
        var id: String { key ?? "" }
    }

    struct GroupInfo: Decodable, Equatable {
        struct Sub: Decodable, Equatable, Identifiable {
            let key: String
            var name: String
            var id: String { key }
        }

        let key: String
        var name: String
        var subs: [Sub] = []

        enum CodingKeys: String, CodingKey { case key, name, subs }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decode(String.self, forKey: .key)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? key
            subs = c.lossyArray(Sub.self, .subs)
        }
    }

    /// A merchant the local model placed on its own: "Looks right" keeps it as a fix.
    struct Guessed: Decodable, Equatable, Identifiable {
        let key: String
        var name: String
        var group: String
        var sub: String?
        var count: Int
        var txns: [String]
        var id: String { key }

        enum CodingKeys: String, CodingKey { case key, name, group, sub, count, txns }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decode(String.self, forKey: .key)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? key
            group = try c.decode(String.self, forKey: .group)
            sub = try? c.decodeIfPresent(String.self, forKey: .sub)
            txns = (try? c.decodeIfPresent([String].self, forKey: .txns)) ?? []
            count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? txns.count
        }
    }

    /// Money in by Venmo or Zelle that may pay back a charge, with the charges it might, best first.
    struct Payback: Decodable, Equatable, Identifiable {
        let id: String
        var name: String
        let day: String
        var amount: Double
        var candidates: [String]

        enum CodingKeys: String, CodingKey { case id, name, day, amount, candidates }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            day = try c.decode(String.self, forKey: .day)
            amount = (try? c.decodeIfPresent(Double.self, forKey: .amount)) ?? 0
            candidates = (try? c.decodeIfPresent([String].self, forKey: .candidates)) ?? []
        }
    }

    struct Payday: Decodable, Equatable {
        var account: String?
        var last: String?
        var next: String
        var every: Int?
        var balance: Double?
        var due: [Due] = []
        var left: Double?

        enum CodingKeys: String, CodingKey { case account, last, next, every, balance, due, left }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            account = try? c.decodeIfPresent(String.self, forKey: .account)
            last = try? c.decodeIfPresent(String.self, forKey: .last)
            next = try c.decode(String.self, forKey: .next)
            every = try? c.decodeIfPresent(Int.self, forKey: .every)
            balance = try? c.decodeIfPresent(Double.self, forKey: .balance)
            due = c.lossyArray(Due.self, .due)
            left = try? c.decodeIfPresent(Double.self, forKey: .left)
        }
    }

    /// One expected bill. `estimate` marks an amount that moves, like a card autopay.
    struct Due: Decodable, Equatable, Identifiable {
        let day: String
        let name: String
        var amount: Double
        var account: String?
        var estimate = false
        var id: String { day + "|" + name + "|" + (account ?? "") }

        enum CodingKeys: String, CodingKey { case day, name, amount, account, estimate }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            day = try c.decode(String.self, forKey: .day)
            name = try c.decode(String.self, forKey: .name)
            amount = (try? c.decodeIfPresent(Double.self, forKey: .amount)) ?? 0
            account = try? c.decodeIfPresent(String.self, forKey: .account)
            estimate = (try? c.decodeIfPresent(Bool.self, forKey: .estimate)) ?? false
        }
    }

    /// Something worth a look over the last 45 days. `question` is what Ask Atlas starts with;
    /// `amount` orders it among the rest and is nil when the vault gives none.
    struct Flag: Decodable, Equatable, Identifiable {
        enum Kind: String { case twice, fee, creep, unusual, other }
        let kind: Kind
        let title: String
        var detail: String
        var amount: Double?
        var day: String
        var question: String
        var txns: [String]
        var id: String { kind.rawValue + "|" + title + "|" + day }

        enum CodingKeys: String, CodingKey { case kind, title, detail, amount, day, question, txns }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = (try? c.decodeIfPresent(String.self, forKey: .kind)).flatMap { $0 }.flatMap(Kind.init) ?? .other
            title = try c.decode(String.self, forKey: .title)
            detail = (try? c.decodeIfPresent(String.self, forKey: .detail)) ?? ""
            amount = (try? c.decodeIfPresent(Double.self, forKey: .amount)).flatMap { $0 }
            day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? ""
            question = (try? c.decodeIfPresent(String.self, forKey: .question)) ?? title
            txns = (try? c.decodeIfPresent([String].self, forKey: .txns)) ?? []
        }

        var symbol: String {
            switch kind {
            case .twice: "square.on.square"
            case .fee: "exclamationmark.circle"
            case .creep: "arrow.up.right"
            case .unusual: "sparkle.magnifyingglass"
            case .other: "questionmark.circle"
            }
        }
    }

    struct CashFlowMonth: Decodable, Equatable, Identifiable {
        let month: String
        var `in`: Double
        var out: Double
        var partial: Bool
        var id: String { month }
        var kept: Double { self.in - out }
    }

    struct Week: Decodable, Equatable, Identifiable {
        let start: String
        var spent: Double
        var id: String { start }
    }

    struct Interest: Decodable, Equatable {
        var since: String?
        var total: Double
        var accounts: [InterestAccount]

        enum CodingKeys: String, CodingKey { case since, total, accounts }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            since = try? c.decodeIfPresent(String.self, forKey: .since)
            total = (try? c.decodeIfPresent(Double.self, forKey: .total)) ?? 0
            accounts = c.lossyArray(InterestAccount.self, .accounts)
        }
    }

    struct InterestAccount: Decodable, Equatable, Identifiable {
        let account: String
        var amount: Double
        var id: String { account }
    }

    struct Account: Decodable, Equatable, Identifiable {
        let id: String
        var name: String
        var kind: String?
        var last4: String?
        var balance: Double?
        var limit: Double?

        enum CodingKeys: String, CodingKey { case id, name, kind, last4, balance, limit }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            kind = try? c.decodeIfPresent(String.self, forKey: .kind)
            last4 = try? c.decodeIfPresent(String.self, forKey: .last4)
            balance = try? c.decodeIfPresent(Double.self, forKey: .balance)
            limit = try? c.decodeIfPresent(Double.self, forKey: .limit)
        }

        /// "Sapphire Card ··1934": the name without its trailing digits, then the last four.
        var label: String {
            guard let last4 else { return name }
            let base = name.replacingOccurrences(of: #"\s*\d{4}\D*$"#, with: "", options: .regularExpression)
            return "\(base.isEmpty ? name : base) ··\(last4)"
        }
    }

    /// A saved fix: every charge from a merchant, or one charge, placed in a group (or "not_spending").
    struct Fix: Decodable, Equatable, Identifiable {
        let scope: String
        let key: String
        var name: String
        var group: String
        var count: Int
        /// A charge fix's posted day ("2026-10-14"), when the charge is in the file; tells two of one
        /// merchant's charges apart in Your fixes.
        var day: String?
        var sub: String?
        /// A payback's charge id (nil: marked not a payback) and that charge's name.
        var charge: String?
        var chargeName: String?
        var id: String { scope + "|" + key }

        enum CodingKeys: String, CodingKey { case scope, key, name, group, count, day, sub, charge, chargeName }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            scope = try c.decode(String.self, forKey: .scope)
            key = try c.decode(String.self, forKey: .key)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? key
            group = (try? c.decodeIfPresent(String.self, forKey: .group)) ?? ""
            count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 0
            day = try? c.decodeIfPresent(String.self, forKey: .day)
            sub = try? c.decodeIfPresent(String.self, forKey: .sub)
            charge = try? c.decodeIfPresent(String.self, forKey: .charge)
            chargeName = try? c.decodeIfPresent(String.self, forKey: .chargeName)
        }
    }

    /// A merchant no rule placed, or one Venmo charge (`scope` charge, keyed by its id). `txns` are
    /// the charges behind it.
    struct Unplaced: Decodable, Equatable, Identifiable {
        let key: String
        var name: String
        var description: String
        var count: Int
        var txns: [String]
        /// The group the local model suggests; the queue shows it first as a hint, and nothing moves until a tap.
        var suggest: MoneyGroup?
        var suggestSub: String?
        var scope: MoneyFixScope = .merchant
        /// A Venmo charge's day and amount, which tell it from the others.
        var day: String?
        var amount: Double?
        var id: String { key }

        enum CodingKeys: String, CodingKey { case key, name, description, count, txns, suggest, suggestSub, scope, day, amount }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decode(String.self, forKey: .key)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? key
            description = (try? c.decodeIfPresent(String.self, forKey: .description)) ?? ""
            txns = (try? c.decodeIfPresent([String].self, forKey: .txns)) ?? []
            count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? txns.count
            suggest = (try? c.decodeIfPresent(String.self, forKey: .suggest)).flatMap { $0 }.flatMap(MoneyGroup.init(rawValue:))
            suggestSub = try? c.decodeIfPresent(String.self, forKey: .suggestSub)
            scope = (try? c.decodeIfPresent(String.self, forKey: .scope)).flatMap { $0 }
                .flatMap(MoneyFixScope.init(rawValue:)).flatMap { $0 == .payback ? nil : $0 } ?? .merchant
            day = try? c.decodeIfPresent(String.self, forKey: .day)
            amount = try? c.decodeIfPresent(Double.self, forKey: .amount)
        }
    }

    struct Transaction: Decodable, Equatable, Identifiable {
        let id: String
        let day: String
        var name: String
        var amount: Double
        var account: String?
        /// The spending group ("food"), which picks the row's color.
        var group: String?
        /// The merchant key a fix over every charge from it matches; nil in a file from before fixes.
        var merchant: String?
        var description: String?
        var sub: String?
        /// Placed by the local model on its own.
        var guessed = false
        /// Money in: the charge it pays back. A charge: how much has come back for it.
        var paysBack: String?
        var paidBack: Double?

        enum CodingKeys: String, CodingKey { case id, day, name, amount, account, group, merchant, description, sub, guessed, paysBack, paidBack }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            day = try c.decode(String.self, forKey: .day)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            amount = (try? c.decodeIfPresent(Double.self, forKey: .amount)) ?? 0
            account = try? c.decodeIfPresent(String.self, forKey: .account)
            group = try? c.decodeIfPresent(String.self, forKey: .group)
            merchant = try? c.decodeIfPresent(String.self, forKey: .merchant)
            description = try? c.decodeIfPresent(String.self, forKey: .description)
            sub = try? c.decodeIfPresent(String.self, forKey: .sub)
            guessed = (try? c.decodeIfPresent(Bool.self, forKey: .guessed)) ?? false
            paysBack = try? c.decodeIfPresent(String.self, forKey: .paysBack)
            paidBack = try? c.decodeIfPresent(Double.self, forKey: .paidBack)
        }
    }
}

/// The questions Personal Finance answers, as Ask Atlas starts them.
enum MoneyQuestions {
    static let wentWhere = "Where did my money go this month?"
    static let moreThanUsual = "Is that more than usual?"
    static let missing = "Anything else I'm missing?"
    static let beforePayday = "So what's left before payday?"
    static let earnVsSpend = "Am I spending more than I make?"
    static let apr = "What's an APR, and what has mine cost me this year?"
    static let afford = "Can I afford a trip this spring?"
    static let save = "How much could I save each month?"

    static let all = [wentWhere, moreThanUsual, missing, beforePayday, earnVsSpend, apr, afford, save]
}

extension MoneyFormat {
    /// "$42.80": spending reads to the cent, unlike net worth.
    static func cents(_ value: Double, hidden: Bool) -> String {
        let sign = value < 0 ? "−" : ""
        return sign + (hidden ? mask : "$" + centsFormatter.string(from: NSNumber(value: abs(value)))!)
    }

    /// Against the usual: "$311 more than usual", "$59 less than usual", "about usual".
    static func versusUsual(_ value: Double, usual: Double, hidden: Bool) -> String {
        let gap = value - usual
        guard abs(gap) >= max(5, usual * 0.05) else { return "About usual" }
        return (hidden ? mask : amount(abs(gap), hidden: false)) + (gap > 0 ? " more than usual" : " less than usual")
    }

    private static let centsFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        return f
    }()
}

extension MoneyPoint {
    /// "Oct 20" from "2026-10-20".
    static func label(day: String) -> String {
        dayFormatter.date(from: day).map { label($0) } ?? day
    }
}

extension KeyedDecodingContainer {
    /// An array where one bad element is skipped instead of failing the whole array.
    func lossyArray<Value: Decodable>(_ type: Value.Type, _ key: Key) -> [Value] {
        ((try? decodeIfPresent([MoneyLossyElement<Value>].self, forKey: key)) ?? []).compactMap(\.value)
    }
}

struct MoneyLossyElement<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

/// Spending's words and small derivations, apart from the view so tests can read them.
enum MoneySpendingCopy {
    struct DotDay: Equatable {
        let day: String
        /// `DeckDot` state: a bill comes out ("done"), nothing ("ahead"), payday ("ask", the plus).
        let state: String
    }

    private static let utc = TimeZone(identifier: "UTC")!

    /// "Spent in October", from the month's first day.
    static func monthTitle(_ month: MoneySpending.Month?) -> String {
        guard let month, let start = MoneyPoint.dayFormatter.date(from: month.start) else { return "Spent this month" }
        return "Spent in " + start.formatted(Date.FormatStyle(timeZone: utc).month(.wide))
    }

    /// "October", from "2026-10".
    static func monthName(_ month: String) -> String {
        MoneyPoint.dayFormatter.date(from: month + "-01")
            .map { $0.formatted(Date.FormatStyle(timeZone: utc).month(.wide)) } ?? month
    }

    /// "Fri, Oct 30".
    static func weekdayLabel(_ day: String) -> String {
        MoneyPoint.dayFormatter.date(from: day)
            .map { $0.formatted(Date.FormatStyle(timeZone: utc).weekday(.abbreviated).month(.abbreviated).day()) } ?? day
    }

    /// "since Jun 20" when the log starts this year, else "since Jan 1".
    static func sinceLabel(_ day: String) -> String { "since " + MoneyPoint.label(day: day) }

    /// The headline's second line: against the same days of earlier months, or why there's no usual yet.
    static func usualLine(_ spending: MoneySpending, hidden: Bool) -> String {
        guard let month = spending.month else { return "" }
        guard let usual = month.usual else {
            return "No usual yet: the log starts \(MoneyPoint.label(day: spending.historyStart ?? month.start))"
        }
        let by = "by " + MoneyPoint.label(day: month.end)
        return MoneyFormat.versusUsual(month.spent, usual: usual.spent, hidden: hidden) + " " + by
    }

    /// Each day from tomorrow through payday (two weeks at most): a dot per day, filled when a bill comes out.
    static func daysUntil(_ payday: MoneySpending.Payday, today: String?) -> [DotDay] {
        guard let today, let start = MoneyPoint.dayFormatter.date(from: today),
              let end = MoneyPoint.dayFormatter.date(from: payday.next) else { return [] }
        let billDays = Set(payday.due.map(\.day))
        var out: [DotDay] = []
        var day = start
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        while out.count < 14, let next = calendar.date(byAdding: .day, value: 1, to: day), next <= end {
            day = next
            let key = MoneyPoint.dayFormatter.string(from: day)
            out.append(DotDay(day: key, state: key == payday.next ? "ask" : billDays.contains(key) ? "done" : "ahead"))
        }
        return out
    }

    static func dotsLabel(_ days: [DotDay]) -> String {
        let bills = days.filter { $0.state == "done" }.count
        return "\(days.count) days to payday, \(bills == 1 ? "1 day" : "\(bills) days") with a bill"
    }

    /// "Left after 4 bills" over the pay account's balance.
    static func leftLabel(_ payday: MoneySpending.Payday, _ spending: MoneySpending) -> String {
        let count = payday.due.count
        let account = spending.account(payday.account)?.label
        let bills = count == 0 ? "Left until payday" : "Left after \(count == 1 ? "1 bill" : "\(count) bills")"
        return account.map { "\(bills) in \($0)" } ?? bills
    }

    /// The next 30 days' bills that Before payday doesn't already list, in the file's order (by day): what its Show all reveals.
    static func laterBills(_ spending: MoneySpending) -> [MoneySpending.Due] {
        let shown = Set((spending.payday?.due ?? []).map(\.id))
        return spending.due.filter { !shown.contains($0.id) }
    }

    static func laterBillsToggle(_ count: Int, showsAll: Bool) -> String {
        showsAll ? "Show fewer" : count == 1 ? "Show 1 more bill" : "Show \(count) more bills"
    }

    static func weeksValue(_ weeks: [MoneySpending.Week], hidden: Bool) -> String {
        guard let last = weeks.last, let high = weeks.max(by: { $0.spent < $1.spent }) else { return "" }
        return "This week \(MoneyFormat.amount(last.spent, hidden: hidden)). Highest \(MoneyFormat.amount(high.spent, hidden: hidden)), week of \(MoneyPoint.label(day: high.start))."
    }

    /// A flag's detail with its dollar amounts masked, the rest kept.
    static func masked(_ text: String) -> String {
        text.replacingOccurrences(of: #"\$[\d,]+(\.\d+)?"#, with: MoneyFormat.mask, options: .regularExpression)
    }

    static func footer(_ spending: MoneySpending) -> String {
        let since = spending.historyStart.map { " History goes back to \(MoneyPoint.label(day: $0)) and grows each day." } ?? ""
        return "From the accounts SimpleFIN syncs each morning; pending charges aren't in yet.\(since) Atlas can get things wrong, so check important figures with your bank."
    }
}
