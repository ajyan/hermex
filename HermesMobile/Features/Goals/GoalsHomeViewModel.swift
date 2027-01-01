import Foundation
import Observation

/// Goals home as the server has it now (`GET /api/goals`), with one-tap check-ins that show at once
/// and roll back if the server doesn't take them. Goals home, its Finished list, and the Daily Deck's
/// goal card (and the deck's front rows) all read through it. Commitments check in for the server's
/// today or yesterday, daily checks and +1s for its today.
@MainActor
@Observable
final class GoalsHomeViewModel {
    private(set) var state: BrainLoadState<GoalsHome> = .loading
    /// The last reload failed while goals were on screen; they stay, with this said above them.
    private(set) var refreshFailed = false
    /// Each goal row with a check-in in flight; more taps on it are ignored.
    private(set) var pending: Set<Key> = []
    private(set) var error: String?
    /// Counts check-ins and +1s the server has taken (not clears or misses), so a screen plays the
    /// success haptic as each one lands (`.sensoryFeedback`).
    private(set) var landedCheckIns = 0

    /// One row of one goal.
    struct Key: Hashable {
        let slug: String
        let row: GoalRowKey
    }

    /// Shared with the deck's Week ahead cards, which confirm through the same server.
    @ObservationIgnored let client: GoalsDataClient
    @ObservationIgnored private let onAPIError: (Error) -> Void
    @ObservationIgnored private var generation = 0
    /// The server's home with the taps in flight on top; `state` shows `edits.shown`.
    @ObservationIgnored private var edits: GoalPendingEdits<GoalsHome, Key>?
    @ObservationIgnored private let onChange: @MainActor (GoalsHome) -> Void
    /// This server's last good home, so the screen opens drawn and refreshes in place.
    @ObservationIgnored private let cache: ModuleHomeCache.Slot?
    /// The +1 just counted, while its row offers Add note and Undo.
    let recentItems: GoalRecentItemWindow<Key>

    /// New goal shows only once the server has served goals: a goal written on a server
    /// without the goals API would never appear.
    var offersNewGoal: Bool {
        if case .loaded = state { return true }
        return false
    }

    /// `onChange` gets the server's home after each check-in lands (the widget saves it).
    init(client: GoalsDataClient, onAPIError: @escaping (Error) -> Void = { _ in },
         onChange: @escaping @MainActor (GoalsHome) -> Void = { _ in },
         recentItems: GoalRecentItemWindow<Key> = GoalRecentItemWindow(),
         cache: ModuleHomeCache.Slot? = nil) {
        self.client = client
        self.onAPIError = onAPIError
        self.onChange = onChange
        self.recentItems = recentItems
        self.cache = cache
        if let home = cache?.value(GoalsHome.self) {
            edits = GoalPendingEdits(home)
            state = .loaded(home)
        }
    }

    /// Loads home. A refresh that fails keeps the goals on screen, and Try again goes back to
    /// the placeholder while it reads. True only when the server answered this read: goals kept
    /// from an earlier one (a failed or cancelled read over them) are not news to anyone.
    @discardableResult
    func load() async -> Bool {
        generation += 1
        let token = generation
        if case .failed = state { state = .loading }
        let sentAt = cache?.stamp()
        do {
            let home = try await client.home()
            guard token == generation, !Task.isCancelled else { return false }
            if edits == nil { edits = GoalPendingEdits(home) } else { edits?.base = home }
            refreshFailed = false
            publish()
            cache?.save(home, sentAt: sentAt)
            return true
        } catch {
            guard token == generation, !Self.isCancellation(error) else { return false }
            onAPIError(error)
            let notFound = (error as? APIError)?.isNotFound ?? false
            if case .loaded = state, !notFound {
                refreshFailed = true  // a failed reload keeps the goals on screen
                return false
            }
            edits = nil
            refreshFailed = false
            if notFound { cache?.remove(GoalsHome.self) }
            state = notFound ? .unavailable : .failed(error.localizedDescription)
            return false
        }
    }

    /// Whether the card shows live check-ins: only on the deck for the server's today. An older
    /// deck, or one left open past midnight until the reload lands, shows the brief's own text.
    func isLive(for deckDate: String) -> Bool {
        guard case .loaded(let home) = state else { return false }
        return home.today == deckDate
    }

    /// The card's goals as the server has them now, in the card's order; a goal closed since the
    /// deck was built drops out. While pages about her are paused, a daily check shows (with its nudge) only if the
    /// card's own line still lists it: the server takes the ones about her out of that line, "Stretch 2/6 · Foot today?".
    func goals(for card: DeckCard, herPaused: Bool = false) -> [GoalSummary] {
        guard case .loaded(let home) = state else { return [] }
        let goals = card.goals.compactMap { slug in home.goals.first { $0.slug == slug } }
        guard herPaused else { return goals }
        let line = " · \(card.fallback ?? "") · "
        return goals.map { goal in
            var goal = goal
            goal.dailyChecks.removeAll { !line.contains(" · \(Self.shortQuestion($0)) · ") }
            let asked = Set(goal.dailyChecks.map(\.id))
            goal.flags.escalations.removeAll { !asked.contains($0.check) }
            return goal
        }
    }

    /// "Foot today: better, same, or worse?" as the card's line has it, "Foot today?" (vault `daily_deck._goal_fallback`).
    private static func shortQuestion(_ check: GoalDailyCheck) -> String {
        let start = check.question.prefix { $0 != ":" }.trimmingCharacters(in: .whitespacesAndNewlines)
        return start.replacing(/\?+$/, with: "") + "?"
    }

    /// Yesterday's commitments: the ones due then, plus any already checked in for that day.
    /// Item rows count whenever, so they live under `itemRows` instead.
    static func yesterdayRows(_ goal: GoalSummary) -> [GoalCommitmentProgress] {
        goal.week.commitments.filter { !$0.isItem && ($0.dueYesterday || $0.yesterday != nil) }
    }

    /// Today's commitments: the ones due today, plus any already checked in for today.
    static func todayRows(_ goal: GoalSummary) -> [GoalCommitmentProgress] {
        goal.week.commitments.filter { !$0.isItem && ($0.dueToday || $0.today != nil) }
    }

    /// The commitments counted by +1 (applications, outreach), shown under "This week".
    static func itemRows(_ goal: GoalSummary) -> [GoalCommitmentProgress] {
        goal.week.commitments.filter(\.isItem)
    }

    /// Commitments due today whose cue is worth a reminder.
    static func todayCues(_ goal: GoalSummary) -> [GoalCommitmentProgress] {
        goal.week.commitments.filter { $0.dueToday && !$0.cue.isEmpty }
    }

    static func key(_ slug: String, _ row: GoalRowKey) -> Key { Key(slug: slug, row: row) }

    func isPending(_ slug: String, _ row: GoalRowKey) -> Bool { pending.contains(Self.key(slug, row)) }

    /// Checks a day commitment in for the server's today or yesterday.
    func checkIn(slug: String, commitment id: String, status: GoalStatus, day: GoalDay) async {
        await send(slug: slug, row: .commitment(id), lands: status != .clear && status != .miss, request: {
            .commitment(slug: slug, date: day == .today ? $0.today : $0.yesterday, asOf: $0.today, id: id, status: status)
        }) { goal, home in
            GoalCheckInEdit.apply(status, to: id, on: day == .today ? home.today : home.yesterday, today: home.today,
                                  yesterday: home.yesterday, in: &goal)
        }
    }

    /// Counts one more item (with its optional note) for the server's today; true once the server has it.
    /// A +1 without a note then offers Add note and Undo for a few seconds (`recentItems`).
    @discardableResult
    func addItem(slug: String, commitment id: String, note: String?) async -> Bool {
        let date = edits?.base.today
        let saved = await sendItem(slug: slug, commitment: id, date: nil, n: 1, note: note)
        if saved, note == nil, let date { recentItems.open(Self.key(slug, .commitment(id)), date: date) }
        return saved
    }

    /// Takes the latest counted item back off.
    func removeLastItem(slug: String, commitment id: String) async {
        await sendItem(slug: slug, commitment: id, date: nil, n: -1, note: nil)
    }

    /// Takes back the +1 just counted, on the day it was counted; nothing once its offer has passed.
    func undoItem(slug: String, commitment id: String) async {
        guard let date = recentItems.take(Self.key(slug, .commitment(id))) else { return }
        await sendItem(slug: slug, commitment: id, date: date, n: -1, note: nil)
    }

    /// Puts `note` on the item just counted on `date`: the server can't edit a note, so it takes the
    /// item back and counts it again with the note, showing the noted item throughout.
    func noteItem(slug: String, commitment id: String, date: String, note: String) async -> GoalItemNoteOutcome {
        let removed = await send(slug: slug, row: .commitment(id), request: {
            .item(slug: slug, date: date, asOf: $0.today, id: id, n: -1, note: nil)
        }) { goal, _ in
            GoalCheckInEdit.addItem(-1, note: nil, to: id, on: date, in: &goal)
            GoalCheckInEdit.addItem(1, note: note, to: id, on: date, in: &goal)
        }
        guard removed else { return .unchanged }
        return await sendItem(slug: slug, commitment: id, date: date, n: 1, note: note) ? .saved : .removed
    }

    /// One +1 or -1 on an item commitment, for `date` or else the server's today.
    @discardableResult
    private func sendItem(slug: String, commitment id: String, date: String?, n: Int, note: String?) async -> Bool {
        await send(slug: slug, row: .commitment(id), lands: n > 0, request: {
            .item(slug: slug, date: date ?? $0.today, asOf: $0.today, id: id, n: n, note: note)
        }) { goal, home in
            GoalCheckInEdit.addItem(n, note: note, to: id, on: date ?? home.today, in: &goal)
        }
    }

    func checkIn(slug: String, check id: String, value: String) async {
        await send(slug: slug, row: .check(id), lands: value != GoalCheckValue.clear, request: {
            .check(slug: slug, date: $0.today, asOf: $0.today, id: id, value: value)
        }) { goal, home in
            GoalCheckInEdit.setCheck(value, id: id, on: home.today, today: home.today, yesterday: home.yesterday,
                                     in: &goal)
        }
    }

    /// Takes a goal's summary from another write (a confirmed week), so the deck's cards agree.
    func apply(_ result: GoalCheckInResult) {
        take(result)
        publish()
    }

    /// Shows the tap at once, posts it, then takes the server's summary of that goal, or drops the
    /// tap (its rollback; other taps in flight stay). A 409 means the server's day moved on, so the
    /// card reloads. `lands` counts a save toward `landedCheckIns`.
    @discardableResult
    private func send(
        slug: String,
        row: GoalRowKey,
        lands: Bool = false,
        request makeRequest: (GoalsHome) -> GoalCheckInRequest,
        edit: @escaping (_ goal: inout GoalSummary, _ home: GoalsHome) -> Void
    ) async -> Bool {
        let key = Self.key(slug, row)
        guard case .loaded = state, var pendingEdits = edits, !pendingEdits.contains(key),
              pendingEdits.base.goals.contains(where: { $0.slug == slug }) else { return false }
        let request = makeRequest(pendingEdits.base).read(whilePaused: pendingEdits.base.isHerPaused)
        pendingEdits.add(key) { home in
            guard let i = home.goals.firstIndex(where: { $0.slug == slug }) else { return }
            let dates = home
            edit(&home.goals[i], dates)
        }
        edits = pendingEdits
        error = nil
        publish()
        do {
            let result = try await client.checkIn(request, clientID: UUID().uuidString)
            edits?.remove(key)
            take(result)
            if lands { landedCheckIns += 1 }
            publish()
            if let home = edits?.base { onChange(home) }
            return true
        } catch {
            edits?.remove(key)
            publish()  // nothing was saved; a failed reload must not keep the tap
            guard !Self.isCancellation(error) else { return false }
            if case .http(409, _)? = error as? APIError {
                await load()
                self.error = "The day changed. Check in again."
                return false
            }
            onAPIError(error)
            self.error = "Couldn't save. Try again."
            return false
        }
    }

    private func take(_ result: GoalCheckInResult) {
        guard let i = edits?.base.goals.firstIndex(where: { $0.slug == result.goal.slug }) else { return }
        // Paused meanwhile from elsewhere, and the goal is about her.
        if result.goal.isAboutHer { edits?.base.goals.remove(at: i) } else { edits?.base.goals[i] = result.goal }
        edits?.base.streak = result.streak
        // Until the whole home is read again, the rest is still what the last reading left.
        if result.isHerPaused { edits?.base.isHerPaused = true }
        // The server's own home, without the taps still in flight, for the next open.
        if let base = edits?.base { cache?.save(base) }
    }

    private func publish() {
        guard let edits else { return }
        state = .loaded(edits.shown)
        let keys = edits.keys
        if pending != keys { pending = keys }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled
    }
}
