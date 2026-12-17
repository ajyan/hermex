import Foundation
import Observation

private func bodyIsCancellation(_ error: Error) -> Bool {
    error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled
}

/// Body home: the next workout, the week, last night's sleep, the lifts, recent sessions, and
/// Hulcher's pending proposals.
@MainActor
@Observable
final class BodyHomeViewModel {
    private(set) var state: BrainLoadState<BodyHome> = .loading
    /// True when the last refresh failed while an older home stays on screen.
    private(set) var refreshFailed = false
    /// Why the last Accept or Skip didn't take; cleared by the next decision or a load.
    private(set) var decideError: String?
    /// Proposal ids with a decision in flight; further taps on them are ignored.
    private(set) var deciding: Set<String> = []
    /// Hulcher's note on the newest finished workout, for his card. Nil until it loads, and when he
    /// hasn't written one.
    private(set) var latestNote: BodyLatestNote?
    /// A yoga session is being logged or taken back; further taps wait for it.
    private(set) var changingActivity = false
    /// Why the last log or removal didn't take; cleared by the next one or a load.
    private(set) var activityError: String?
    /// Goes up each time the server takes a logged session, for the success haptic.
    private(set) var landedLogs = 0
    /// The first read for Hulcher's note has answered (with a note, without one, or failed), so his card
    /// can say what's there instead of standing in for it.
    private(set) var noteLoaded = false

    @ObservationIgnored private let client: BodyDataClient
    @ObservationIgnored private let onAPIError: (Error) -> Void
    @ObservationIgnored private var generation = 0
    /// This server's last good home and note, so the screen opens drawn and refreshes in place.
    @ObservationIgnored private let cache: ModuleHomeCache.Slot?

    init(client: BodyDataClient, onAPIError: @escaping (Error) -> Void = { _ in },
         cache: ModuleHomeCache.Slot? = nil) {
        self.client = client
        self.onAPIError = onAPIError
        self.cache = cache
        guard let home = cache?.value(BodyHome.self) else { return }
        state = .loaded(home)
        // Hulcher's note is kept only for the workout it is about.
        if let note = cache?.value(BodyLatestNote.self), note.session.id == home.sessions.first?.id {
            latestNote = note
            noteLoaded = true
        }
    }

    /// Loads home. A refresh that fails (other than a 404) keeps what's on screen, and Try again
    /// goes back to the placeholder while it reads.
    func load() async {
        generation += 1
        let token = generation
        if case .failed = state { state = .loading }
        let sentAt = cache?.stamp()
        do {
            let home = try await client.home()
            guard token == generation, !Task.isCancelled else { return }
            activityError = nil
            show(home, sentAt: sentAt)
            await loadLatestNote(home.sessions.first, token: token)
        } catch {
            guard token == generation, !bodyIsCancellation(error) else { return }
            onAPIError(error)
            let notFound = (error as? APIError)?.isNotFound ?? false
            if case .loaded = state, !notFound {
                refreshFailed = true  // the older home stays, and says so
                return
            }
            refreshFailed = false
            if notFound { cache?.remove(BodyHome.self) }
            state = notFound ? .unavailable : .failed(error.localizedDescription)
        }
    }

    /// Shows a home the server answered with and keeps it for the next open. A read passes when
    /// it was sent; an answer to a write passes nothing.
    private func show(_ home: BodyHome, sentAt: Date? = nil) {
        state = .loaded(home)
        refreshFailed = false
        cache?.save(home, sentAt: sentAt)
    }

    /// Reads the newest session for Hulcher's note. Home doesn't carry it, and a note is written a
    /// little after its workout, so a session with none yet is read again on the next load. A
    /// failed read leaves the note as it was.
    private func loadLatestNote(_ newest: BodySessionSummary?, token: Int) async {
        guard let newest else {
            latestNote = nil
            noteLoaded = true
            return
        }
        if latestNote?.session.id == newest.id { return }
        let session = try? await client.session(id: newest.id)
        guard token == generation, !Task.isCancelled else { return }
        if let session {
            latestNote = session.coachNote.map { BodyLatestNote(session: newest, note: $0) }
            if let latestNote { cache?.save(latestNote) }
        }
        noteLoaded = true
    }

    /// Accepts or skips a proposal. It leaves the list at once and comes back where it was if the
    /// server doesn't take the decision; one the server already decided (404, 409) stays gone. An
    /// accepted proposal can change a lift's weight, so a successful accept reloads home.
    func decide(_ proposal: BodyProposal, accept: Bool) async {
        guard case .loaded(let before) = state, !deciding.contains(proposal.id),
              let index = before.proposals.firstIndex(where: { $0.id == proposal.id }) else { return }
        deciding.insert(proposal.id)
        decideError = nil
        replaceProposals(before.proposals.filter { $0.id != proposal.id })
        defer { deciding.remove(proposal.id) }
        do {
            _ = try await client.decide(proposalID: proposal.id, accept: accept)
        } catch {
            if BodyProposal.isAlreadyDecided(error) { return forget(proposal) }
            // Roll back even when cancelled, so a dismissed screen never loses the proposal.
            if !bodyIsCancellation(error) {
                onAPIError(error)
                decideError = "Couldn't save that. Try again."
            }
            restore(proposal, at: index)
            return
        }
        forget(proposal)
        if accept { await load() }
    }

    /// Logs a yoga session of `minutes` for today. Home changes only once the server has saved it.
    func logYoga(minutes: Int) async {
        if await changeActivity({ try await $0.logActivity(kind: "yoga", minutes: minutes) }) { landedLogs += 1 }
    }

    /// Takes back an activity he logged by hand.
    func remove(_ activity: BodyActivity) async {
        guard activity.removable else { return }
        _ = await changeActivity { try await $0.removeActivity(id: activity.id) }
    }

    /// Runs a log or removal and shows the home the server answers with; true when the server took
    /// it. A newer load wins over this one's answer.
    private func changeActivity(_ call: (BodyDataClient) async throws -> BodyHome) async -> Bool {
        guard !changingActivity else { return false }
        changingActivity = true
        activityError = nil
        defer { changingActivity = false }
        generation += 1
        let token = generation
        do {
            let home = try await call(client)
            if token == generation { show(home) }
            return true
        } catch {
            guard !bodyIsCancellation(error) else { return false }
            onAPIError(error)
            activityError = "Couldn't save that. Try again."
            return false
        }
    }

    /// Takes a proposal the server has decided out of the kept home, so the next open doesn't
    /// offer it again. Only that one: another still in flight may yet come back.
    private func forget(_ proposal: BodyProposal) {
        guard let cache, let home = cache.value(BodyHome.self) else { return }
        cache.save(home.with(proposals: home.proposals.filter { $0.id != proposal.id }))
    }

    private func replaceProposals(_ proposals: [BodyProposal]) {
        guard case .loaded(let home) = state else { return }
        state = .loaded(home.with(proposals: proposals))
    }

    private func restore(_ proposal: BodyProposal, at index: Int) {
        guard case .loaded(let home) = state, !home.proposals.contains(where: { $0.id == proposal.id }) else { return }
        var proposals = home.proposals
        proposals.insert(proposal, at: min(index, proposals.count))
        state = .loaded(home.with(proposals: proposals))
    }
}

extension BodyHome {
    init(phase: String, phaseLabel: String, starts: String?, next: BodyNext?, week: BodyWeek, sleep: BodyHomeSleep?,
         lifts: [BodyHomeLift], sessions: [BodySessionSummary], activity: [BodyActivity] = [],
         logKinds: [String] = [], proposals: [BodyProposal], changes: [BodyChange] = [], gaps: [String], watching: [BodyWatching] = []) {
        self.phase = phase
        self.phaseLabel = phaseLabel
        self.starts = starts
        self.next = next
        self.week = week
        self.sleep = sleep
        self.lifts = lifts
        self.sessions = sessions
        self.activity = activity
        self.logKinds = logKinds
        self.proposals = proposals
        self.changes = changes
        self.gaps = gaps
        self.watching = watching
    }

    /// This home with `proposals` swapped in.
    func with(proposals: [BodyProposal]) -> BodyHome {
        BodyHome(phase: phase, phaseLabel: phaseLabel, starts: starts, next: next, week: week, sleep: sleep,
                 lifts: lifts, sessions: sessions, activity: activity, logKinds: logKinds, proposals: proposals,
                 changes: changes, gaps: gaps, watching: watching)
    }

    /// The activity list's rows: the server's, or his finished workouts from a server without the list.
    var activityRows: [BodyActivity] {
        activity.isEmpty ? sessions.map(BodyActivity.init(session:)) : activity
    }
}

/// The words and numbers Body home composes from the server's values.
enum BodyHomeCopy {
    /// "Last night · 7h 12m"; just "Last night" when Garmin sent no hours.
    static func sleepTitle(hours: Double?) -> String {
        guard let hours else { return "Last night" }
        let minutes = Int((hours * 60).rounded())
        return "Last night · \(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }

    /// "Rated 4 · 10:48 → 6:05", leaving out whatever Garmin didn't send; nil when it sent none of it.
    static func sleepDetail(_ sleep: BodyHomeSleep) -> String? {
        var parts: [String] = []
        if let quality = sleep.quality { parts.append("Rated \(quality)") }
        if let bed = clock(sleep.bed), let wake = clock(sleep.wake) { parts.append("\(bed) → \(wake)") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "2026-11-29T23:10" reads "11:10", the 12-hour clock without am/pm.
    static func clock(_ iso: String?) -> String? {
        guard let iso, let time = iso.split(separator: "T").last, iso.contains("T") else { return nil }
        let parts = time.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        return "\(hour % 12 == 0 ? 12 : hour % 12):\(String(format: "%02d", minute))"
    }

    /// "2026-11-27" reads "Fri, Nov 27"; the input unchanged when it isn't a date.
    static func sessionDate(_ iso: String) -> String {
        guard let date = parser.date(from: iso) else { return iso }
        return display.string(from: date)
    }

    /// Hulcher's card on Body home: "Hulcher · after Pull, Mon, Nov 9"; just "Hulcher" with no note to date.
    static func hulcherKicker(_ latest: BodyLatestNote?) -> String {
        guard let latest else { return "Hulcher" }
        return "Hulcher · after \(latest.session.label), \(sessionDate(latest.session.date))"
    }

    /// "52 min" or "1 h 18 min", or nil for a workout with no length worth showing: no start, or
    /// under a minute (one logged after the fact, all at once).
    static func minutes(_ minutes: Int?) -> String? {
        guard let minutes, minutes > 0 else { return nil }
        guard minutes >= 60 else { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    /// "Sat, Nov 21 · 58 min · 4.6 mi · Garmin" for what the watch recorded; a workout of his reads
    /// as `sessionSubtitle` does.
    static func activitySubtitle(_ activity: BodyActivity) -> String {
        var parts = [sessionDate(activity.date)]
        if let length = minutes(activity.minutes) { parts.append(length) }
        if let distance = activity.distanceLabel { parts.append(distance) }
        if activity.trimmed { parts.append("one set dropped") }
        if activity.autoFinished { parts.append("saved itself") }
        if let source = activity.source { parts.append(source) }
        return parts.joined(separator: " · ")
    }

    /// The lengths the Log yoga menu offers, in minutes: the usual lengths of a video.
    static let yogaLengths = [10, 15, 20, 30, 45, 60]

    /// The active-minute pips: `total` for the goal with `filled` of them earned, and `extra` small
    /// ones for each further pip's worth past the goal (no more than another goal's worth). Never
    /// more than twelve to the goal, so the row fits its card whatever the server sends.
    static func activePips(_ active: BodyActiveMinutes) -> (filled: Int, total: Int, extra: Int) {
        let pip = max(active.pip, 1)
        let total = min(max(active.goal / pip, 1), 12)
        let earned = max(active.minutes, 0) / pip
        return (min(earned, total), total, min(max(earned - total, 0), total))
    }

    /// What VoiceOver reads after "Active minutes" in place of the pips: "116 of 150. Runs count
    /// double.", or "225, past the 150 goal. Runs count double."
    static func activeValue(_ active: BodyActiveMinutes) -> String {
        let count = active.minutes >= active.goal
            ? "\(active.minutes), past the \(active.goal) goal" : "\(active.minutes) of \(active.goal)"
        return "\(count). Runs count double."
    }

    /// "Fri, Nov 27 · 52 min · one set dropped"; a workout the server closed ends "saved itself".
    static func sessionSubtitle(_ session: BodySessionSummary) -> String {
        var parts = [sessionDate(session.date)]
        if let length = minutes(session.minutes) { parts.append(length) }
        if session.trimmed { parts.append("one set dropped") }
        if session.autoFinished { parts.append("saved itself") }
        return parts.joined(separator: " · ")
    }

    /// The weekday names for the done days of a Monday-first week row: "Monday and Wednesday",
    /// or "none yet this week". What VoiceOver reads in place of the dots.
    /// A week that is over (a review's) reads "none that week".
    static func doneDays(_ states: [BodyDayState], closed: Bool = false) -> String {
        let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        let done = states.prefix(7).enumerated().filter { $0.element == .done }.map { names[$0.offset] }
        guard done.isEmpty else { return ListFormatter.localizedString(byJoining: done) }
        return closed ? "none that week" : "none yet this week"
    }

    /// The labels of the workouts finished this week, in day order: "Push, Legs"; nil when none.
    static func liftedLabels(week: BodyWeek, sessions: [BodySessionSummary]) -> String? {
        let labels = week.days.compactMap { day in sessions.first { $0.date == day }?.label }
        return labels.isEmpty ? nil : labels.joined(separator: ", ")
    }

    /// What a lift row says for VoiceOver, since its dots are drawn: "Incline bench, 150 lb, up from
    /// 145 lb. Last time 4 of 4 sets hit the top of the range."
    /// The lifts under the body part they train ("Chest", "Back", ...), body parts in `muscleOrder`
    /// and lifts in the server's order. A lift the plan has not tagged files under its day.
    static func liftGroups(_ lifts: [BodyHomeLift]) -> [BodyLiftGroup] {
        var groups: [BodyLiftGroup] = []
        for lift in lifts {
            let muscle = lift.muscle.flatMap { $0.isEmpty ? nil : $0 }
            // A day and a body part can share a name ("legs"), so the id says which it is.
            let id = muscle.map { "muscle:\($0)" } ?? "day:\(lift.day)"
            let title = muscle ?? lift.day
            if let index = groups.firstIndex(where: { $0.id == id }) {
                groups[index].lifts.append(lift)
            } else {
                groups.append(BodyLiftGroup(id: id, title: title.isEmpty ? "Other" : title.capitalized, lifts: [lift]))
            }
        }
        // A stable sort: tagged body parts first in their fixed order, the rest as the server sent them.
        func rank(_ group: BodyLiftGroup) -> Int {
            muscleOrder.firstIndex { "muscle:\($0)" == group.id } ?? muscleOrder.count
        }
        return groups.enumerated().sorted { a, b in
            rank(a.element) == rank(b.element) ? a.offset < b.offset : rank(a.element) < rank(b.element)
        }.map(\.element)
    }

    /// The vault's `MUSCLES`, in the order Body home lists them.
    static let muscleOrder = ["chest", "shoulders", "back", "arms", "legs", "core"]

    static func liftSummary(_ lift: BodyHomeLift) -> String {
        var parts = [lift.name, lift.weightLabel]
        if lift.up { parts.append(lift.upFromLabel.map { "up from \($0)" } ?? "going up") }
        var text = parts.joined(separator: ", ")
        if !lift.dots.isEmpty {
            let hit = lift.dots.filter { $0 }.count
            text += lift.goalReps == nil
                ? ". Last time \(hit) of \(lift.dots.count) sets hit the top of the range"
                : ". Last time \(hit) of \(lift.dots.count) sets at goal"
        }
        return text
    }

    /// "Goal 8·7·6·6" for a lift measured against a rep goal.
    static func goalLabel(_ reps: [Int]) -> String {
        "Goal " + reps.map(String.init).joined(separator: "·")
    }

    /// The other days of the Push/Legs/Pull rotation for the Other day menu, leaving out any already
    /// finished `today` ("2026-11-30"): the server would answer a second one with 409.
    static func otherDays(than day: String, sessions: [BodySessionSummary] = [], today: String = "") -> [String] {
        let finishedToday = Set(sessions.filter { $0.date == today }.map(\.day))
        return ["push", "legs", "pull"].filter { $0 != day && !finishedToday.contains($0) }
    }

    /// "Push done · 32 min" for the newest workout finished `today`, or nil.
    static func doneToday(_ sessions: [BodySessionSummary], today: String) -> String? {
        guard let session = sessions.first(where: { $0.date == today }) else { return nil }
        let label = session.label.isEmpty ? session.day.capitalized : session.label
        return ["\(label) done", minutes(session.minutes)].compactMap { $0 }.joined(separator: " · ")
    }

    /// The phone's calendar day as the server writes dates, "2026-11-30".
    static func localDay(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// What VoiceOver reads for a week row's dots: the done days, then the row's subtitle
    /// ("Monday and Wednesday. Push, Legs").
    static func weekValue(_ states: [BodyDayState], subtitle: String?, closed: Bool = false) -> String {
        [doneDays(states, closed: closed), subtitle].compactMap { $0 }.joined(separator: ". ")
    }

    private static let parser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let display: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return f
    }()
}

/// Hulcher's note with the workout it is about.
struct BodyLatestNote: Equatable {
    let session: BodySessionSummary
    let note: BodyCoachNote
}

/// One section of Body home's Lifts card.
struct BodyLiftGroup: Identifiable, Equatable {
    let id: String
    let title: String
    var lifts: [BodyHomeLift]
}
