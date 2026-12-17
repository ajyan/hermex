import Foundation
import Observation

/// The finish screen (board 7): the how-was-it check, then Hulcher's note and any new proposals.
/// It saves through `WorkoutViewModel.finish`, which sends the last sets first, and re-reads the
/// session until the coach note has been written.
@MainActor
@Observable
final class WorkoutFinishViewModel {
    /// Asking the check questions, finishing on the server, or finished and waiting for Hulcher.
    enum Phase: Equatable { case asking, saving, saved }

    var effort: BodyEffort = .solid
    var back: BodyCondition = .fine
    var shoulders: BodyCondition = .fine
    /// The 0 to 10 pain score and the lift it hurt on; only sent while Lower back or Shoulder
    /// blades reads Pain.
    var painScore: Int?
    var painLift: String?
    var note = ""

    private(set) var phase: Phase = .asking
    /// Goes up each time the server takes this finish, for the success haptic. A workout that
    /// was already finished elsewhere reaches `saved` without it.
    private(set) var landedFinishes = 0
    private(set) var saveError: String?
    /// Hulcher's note, once the server has written it.
    private(set) var coachNote: BodyCoachNote?
    /// The scheduled reads for Hulcher's note ran out without one; pull to refresh still reads again.
    private(set) var noteWaitEnded = false
    /// New proposals the rules raised when the workout finished, until decided.
    private(set) var proposals: [BodyProposal] = []
    private(set) var decideError: String?
    private(set) var deciding: Set<String> = []
    /// The workout as the server closed it, with its start and finish stamps; the summary's
    /// minutes come from it. The live session never carries `started`.
    private(set) var finishedSession: BodySession?

    @ObservationIgnored private let workout: WorkoutViewModel
    @ObservationIgnored private let client: BodyDataClient
    @ObservationIgnored private let onAPIError: (Error) -> Void
    @ObservationIgnored private var finishedID: String?
    /// When to read the session again for Hulcher's note, counted from the save.
    @ObservationIgnored private let noteDelays: [Duration]
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void

    init(workout: WorkoutViewModel, client: BodyDataClient, onAPIError: @escaping (Error) -> Void = { _ in },
         noteDelays: [Duration] = [.seconds(10), .seconds(30), .seconds(90)],
         sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.workout = workout
        self.client = client
        self.onAPIError = onAPIError
        self.noteDelays = noteDelays
        self.sleep = sleep
        prefillFromHurts()
    }

    /// Starts the check from what he logged mid-workout: the last back or shoulder hurt marks that
    /// part as Pain on its lift, and every hurt goes into the note ("Back hurt during DB bench, 9:02").
    private func prefillFromHurts() {
        guard let session = workout.session, !session.hurts.isEmpty else { return }
        let names = Dictionary(session.exercises.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        if let last = session.hurts.last(where: { $0.part != .other }) {
            if last.part == .back { back = .pain } else { shoulders = .pain }
            if painLifts.contains(where: { $0.id == last.lift }) { painLift = last.lift }
        }
        note = session.hurts.map { WorkoutFinishCopy.hurtLine($0, liftName: names[$0.lift]) }.joined(separator: ". ")
    }

    var day: String { workout.session?.day ?? workout.day ?? "" }

    /// The lifts the pain can be pinned on: this session's work lifts, not the warm-up.
    var painLifts: [BodyExercise] {
        (workout.session?.exercises ?? []).filter { $0.section != .warmup }
    }

    var asksPain: Bool { back == .pain || shoulders == .pain }

    /// Pain needs a score and a lift before the workout can be saved.
    var canSave: Bool {
        phase == .asking && (!asksPain || (painScore != nil && painLift != nil))
    }

    var check: BodyCheck {
        BodyCheck(
            effort: effort, back: back, shoulders: shoulders,
            pain: asksPain ? painScore.flatMap { score in painLift.map { BodyPain(score: score, lift: $0) } } : nil,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// "52 min · 11 lifts · 2 went up", from the finished session once saved and from now before.
    var summary: String? {
        guard let session = finishedSession ?? workout.session else { return nil }
        return WorkoutFinishCopy.summary(session, now: Date())
    }

    /// The workout the lift-by-lift results draw once it is saved: the server's closed copy, or the
    /// phone's own when the finish answer never came back.
    var resultsSession: BodySession? { finishedSession ?? workout.session }

    /// Moves the pain score one step. The first tap from no score starts at 5.
    func stepPain(_ delta: Int) {
        painScore = BodyPainScore.stepped(painScore, by: delta)
    }

    /// Finishes the workout. A failure returns to the form with the reason and everything he entered.
    func save() async {
        guard canSave else { return }
        phase = .saving
        saveError = nil
        guard let result = await workout.finish(check: check) else {
            if workout.saveStatus == .finished {
                // Already finished elsewhere: nothing to save, so go on to Hulcher's note.
                finishedID = workout.session?.id
                saveError = nil
                phase = .saved
                await refreshNote()
                return
            }
            phase = .asking
            saveError = workout.finishError ?? "Couldn't save the workout. Try again."
            return
        }
        finishedID = result.session.id
        finishedSession = result.session
        coachNote = result.session.coachNote
        proposals = result.proposals.filter(\.isPending)
        landedFinishes += 1
        phase = .saved
    }

    /// After saving, reads the session again about 10 s, 30 s and 90 s after the save, stopping as
    /// soon as Hulcher's note is there. The view runs it in `.task(id: phase)`, so leaving cancels it.
    func awaitNote() async {
        guard phase == .saved else { return }
        var waited: Duration = .zero
        for delay in noteDelays {
            guard coachNote == nil else { return }
            do { try await sleep(delay - waited) } catch { return }
            waited = delay
            guard !Task.isCancelled else { return }
            await refreshNote()
        }
        if coachNote == nil { noteWaitEnded = true }
    }

    /// Reads the finished session again for Hulcher's note, which the server writes a little after the
    /// save. A failed read changes nothing; the next scheduled read or pull to refresh tries again.
    func refreshNote() async {
        guard phase == .saved, let id = finishedID else { return }
        guard let session = try? await client.session(id: id), !Task.isCancelled else { return }
        // A workout finished elsewhere (409) has no finish stamp until it is read back.
        if session.finished != nil { finishedSession = session }
        if let note = session.coachNote { coachNote = note }
    }

    /// Accepts or skips a proposal. It leaves the list at once and returns if the server says no;
    /// one the server already decided (404, 409) stays gone.
    func decide(_ proposal: BodyProposal, accept: Bool) async {
        guard let index = proposals.firstIndex(where: { $0.id == proposal.id }),
              !deciding.contains(proposal.id) else { return }
        deciding.insert(proposal.id)
        decideError = nil
        proposals.remove(at: index)
        defer { deciding.remove(proposal.id) }
        do {
            _ = try await client.decide(proposalID: proposal.id, accept: accept)
        } catch {
            if BodyProposal.isAlreadyDecided(error) { return }
            if !(error is CancellationError), (error as? URLError)?.code != .cancelled {
                onAPIError(error)
                decideError = "Couldn't save that. Try again."
            }
            if !proposals.contains(where: { $0.id == proposal.id }) {
                proposals.insert(proposal, at: min(index, proposals.count))
            }
        }
    }
}

/// The words the finish screen composes.
enum WorkoutFinishCopy {
    static func title(day: String) -> String { "\(day.capitalized) done" }

    /// "Back hurt during DB bench, 9:02"; "Something hurt" for a part that isn't back or shoulders.
    static func hurtLine(_ hurt: BodyHurt, liftName: String?) -> String {
        let what = switch hurt.part {
        case .back: "Back hurt"
        case .shoulders: "Shoulders hurt"
        case .other: "Something hurt"
        }
        let during = liftName.map { " during \($0)" } ?? ""
        return what + during + (clock(hurt.at).map { ", \($0)" } ?? "")
    }

    /// "9:02" from a local stamp, or nil when it doesn't parse.
    static func clock(_ stamp: String) -> String? {
        let parts = stamp.split(separator: "T")
        guard parts.count == 2 else { return nil }
        let hm = parts[1].split(separator: ":")
        guard hm.count >= 2, let h = Int(hm[0]), let m = Int(hm[1]) else { return nil }
        let hour = h % 12 == 0 ? 12 : h % 12
        return String(format: "%d:%02d", hour, m)
    }

    /// "Hulcher · after Push".
    static func kicker(day: String) -> String { "Hulcher · after \(day.capitalized)" }

    /// "52 min · 11 lifts · 2 went up". Minutes run from the start to `finished`, or to `now` while
    /// he is still on the check; they're left out when the session has no readable start or ran
    /// under a minute.
    static func summary(_ session: BodySession, finished: String? = nil, now: Date) -> String {
        let done = session.exercises.filter { $0.section != .warmup && $0.sets.contains(where: \.done) }
        var parts: [String] = []
        if let start = session.started.flatMap(date) {
            let end = (finished ?? session.finished).flatMap(date) ?? now
            let minutes = Int((end.timeIntervalSince(start) / 60).rounded())
            if let length = BodyHomeCopy.minutes(minutes) { parts.append(length) }
        }
        parts.append(done.count == 1 ? "1 lift" : "\(done.count) lifts")
        parts.append("\(done.filter(\.up).count) went up")
        return parts.joined(separator: " · ")
    }

    /// The server's naive local timestamp, "2026-11-23T07:52:00".
    static func date(_ stamp: String) -> Date? {
        stampFormatter.date(from: String(stamp.prefix(19)))
    }

    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter
    }()
}
