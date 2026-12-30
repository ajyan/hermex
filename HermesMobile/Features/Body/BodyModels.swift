import Foundation

// Models for the Body API on this user's `hermes-webui` fork (`api/vault_body.py`, over the
// vault's `tools/gym.py`). Every field decodes tolerantly and keys are literal snake_case, so
// decode with `PrepDecoding`. The workout document (`BodySession`, `BodyExercise`, `BodySet`,
// `BodyCheck`) also encodes: the app saves it whole, and `sendData(body:)` leaves snake_case keys alone.

/// Decodes an element or yields nil, so one bad element never fails its array.
private struct BodyLossy<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

private extension KeyedDecodingContainer {
    func string(_ key: Key) -> String {
        (try? decodeIfPresent(String.self, forKey: key)) ?? ""
    }

    func int(_ key: Key) -> Int {
        (try? decodeIfPresent(Int.self, forKey: key)) ?? 0
    }

    func bool(_ key: Key) -> Bool {
        (try? decodeIfPresent(Bool.self, forKey: key)) ?? false
    }

    func optional<Value: Decodable>(_ type: Value.Type, _ key: Key) -> Value? {
        try? decodeIfPresent(Value.self, forKey: key)
    }

    func lossy<Value: Decodable>(_ type: Value.Type, _ key: Key) -> [Value] {
        ((try? decodeIfPresent([BodyLossy<Value>].self, forKey: key)) ?? []).compactMap(\.value)
    }

    func strings(_ key: Key) -> [String] {
        (try? decodeIfPresent([String].self, forKey: key)) ?? []
    }
}

// MARK: - Formatting

enum BodyFormat {
    /// How a lift's load reads on the phone, mirroring `gym.weight_label`: "150 lb", "42.5s"
    /// (each hand), "BW", "Band", "Light cable", and "—" when a weighted lift has no weight yet.
    static func weightLabel(unit: String, weight: Double?) -> String {
        switch unit {
        case "bw": return "BW"
        case "band": return "Band"
        case "cable": return "Light cable"
        default: break
        }
        guard let weight else { return "—" }
        return unit == "lb_each" ? "\(number(weight))s" : "\(number(weight)) lb"
    }

    /// A weight without a trailing ".0": 150 reads "150", 42.5 reads "42.5".
    static func number(_ value: Double) -> String {
        String(format: "%g", value)
    }
}

// MARK: - Small enums

/// One day in a week row. `off` is a rest day with nothing due, never "missed".
enum BodyDayState: String, Hashable, Sendable, Decodable {
    case done, off, today, ahead, unknown

    init(from decoder: Decoder) throws {
        self = BodyDayState(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .unknown
    }
}

/// Where a lift sits in a day: the warm-up comes first. An unknown section reads as `main`.
enum BodySection: String, Hashable, Sendable, Codable {
    case warmup, main, superset, optional, finisher

    /// The sections a rough night or a deload trims; the warm-up and finisher never change.
    var isTrimmable: Bool { [.main, .superset, .optional].contains(self) }

    init(from decoder: Decoder) throws {
        self = BodySection(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .main
    }
}

/// How hard the session was, from the finish check.
enum BodyEffort: String, Hashable, Sendable, Codable, CaseIterable {
    case easy, solid, grinder

    init(from decoder: Decoder) throws {
        self = BodyEffort(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .solid
    }
}

/// How a body part felt, from the finish check.
enum BodyCondition: String, Hashable, Sendable, Codable, CaseIterable {
    case fine, tight, pain

    init(from decoder: Decoder) throws {
        self = BodyCondition(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .fine
    }
}

// MARK: - The workout document

/// One set of one lift. A weight is nil for bodyweight, band and cable lifts, and for a lift
/// (Lat pulldown) that has no weight yet: the workout lets him type one in. `uid` is the set's
/// identity on this phone (a row id): it is never sent and doesn't take part in equality. `left` is
/// his answer to "how many more could you have done?" after the set: 0 to 3, where 3 means 3 or more.
/// `at` is when he ticked it (`2026-11-07T09:02:00`, local), which the server reads his rest and heart rate
/// from; no row shows it, so it stays out of equality too.
struct BodySet: Codable, Hashable, Sendable {
    let uid = UUID()

    enum Kind: String, Hashable, Sendable, Codable {
        case warm, work

        init(from decoder: Decoder) throws {
            self = Kind(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .work
        }
    }

    var kind: Kind
    var weight: Double?
    var reps: Int?
    var holdS: Int?
    var distanceYd: Int?
    var done: Bool
    var left: Int?
    var at: String?

    private enum CodingKeys: String, CodingKey {
        case kind, weight, reps, holdS = "hold_s", distanceYd = "distance_yd", done, left, at
    }

    init(kind: Kind = .work, weight: Double? = nil, reps: Int? = nil, holdS: Int? = nil,
         distanceYd: Int? = nil, done: Bool = false, left: Int? = nil) {
        self.kind = kind
        self.weight = weight
        self.reps = reps
        self.holdS = holdS
        self.distanceYd = distanceYd
        self.done = done
        self.left = left
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = c.optional(Kind.self, .kind) ?? .work
        weight = c.optional(Double.self, .weight)
        reps = c.optional(Int.self, .reps)
        holdS = c.optional(Int.self, .holdS)
        distanceYd = c.optional(Int.self, .distanceYd)
        done = c.bool(.done)
        left = c.optional(Int.self, .left)
        at = c.optional(String.self, .at)
    }

    static func == (lhs: BodySet, rhs: BodySet) -> Bool {
        lhs.kind == rhs.kind && lhs.weight == rhs.weight && lhs.reps == rhs.reps && lhs.holdS == rhs.holdS
            && lhs.distanceYd == rhs.distanceYd && lhs.done == rhs.done && lhs.left == rhs.left
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(weight)
        hasher.combine(reps)
        hasher.combine(holdS)
        hasher.combine(distanceYd)
        hasher.combine(done)
        hasher.combine(left)
    }
}

/// What a lift asks for: a rep range `[lo, hi]`, a hold in seconds, or a distance in yards.
struct BodyTarget: Codable, Hashable, Sendable {
    var reps: [Int]?
    var holdS: Int?
    var distanceYd: Int?

    private enum CodingKeys: String, CodingKey { case reps, holdS = "hold_s", distanceYd = "distance_yd" }

    init(reps: [Int]? = nil, holdS: Int? = nil, distanceYd: Int? = nil) {
        self.reps = reps
        self.holdS = holdS
        self.distanceYd = distanceYd
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reps = c.optional([Int].self, .reps)
        holdS = c.optional(Int.self, .holdS)
        distanceYd = c.optional(Int.self, .distanceYd)
    }
}

/// One logged set from the lift's last session. `done` is nil on a workout saved before the
/// server sent it, which reads as done.
struct BodyLastSet: Codable, Hashable, Sendable {
    var weight: Double?
    var reps: Int?
    var holdS: Int?
    var distanceYd: Int?
    var done: Bool?

    private enum CodingKeys: String, CodingKey { case weight, reps, holdS = "hold_s", distanceYd = "distance_yd", done }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weight = c.optional(Double.self, .weight)
        reps = c.optional(Int.self, .reps)
        holdS = c.optional(Int.self, .holdS)
        distanceYd = c.optional(Int.self, .distanceYd)
        done = c.optional(Bool.self, .done)
    }
}

/// A rest trial he accepted on a lift: how many of its workouts count so far, and what they showed once all do.
struct BodyTrial: Codable, Hashable, Sendable {
    var done: Int
    var of: Int
    var verdict: String?

    private enum CodingKeys: String, CodingKey { case done, of, verdict }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        done = c.int(.done)
        of = c.int(.of)
        verdict = c.optional(String.self, .verdict)
    }

    var isRunning: Bool { verdict == nil && done < of }
}

/// One lift in a workout. `weightLabel` and `up` come from the server's prescription (a bump
/// is already applied); `last` is what he did last time; `repsLeft` is his answer to "how many
/// more could you have done?" on a big lift. `hinge` marks a lift the morning offer can move.
/// `coach` is Hulcher's cue for the lift and `focusCheck` his answer to its question (`yes`, `mostly`
/// or `no`); `loads` names the body areas the lift loads. All three are nil from a server without them.
struct BodyExercise: Codable, Hashable, Sendable, Identifiable {
    let id: String
    var name: String
    var section: BodySection
    var big: Bool
    var hinge: Bool
    var unit: String
    var perSide: Bool
    var target: BodyTarget
    var weightLabel: String
    var up: Bool
    var upFrom: Double?
    var goalReps: [Int]?
    var last: [BodyLastSet]
    var sets: [BodySet]
    var repsLeft: Int?
    var note: String?
    var coach: BodyCoach?
    var focusCheck: String?
    var loads: [String]?
    /// The lift this one is supersetted with (`with`): the server puts it right after that lift.
    var pairedWith: String?
    /// The warm-up block this move belongs to ("Core", "Hips"); nil on a lift.
    var group: String?
    /// The weights he can load for this lift, lightest first; empty when the server doesn't know.
    var weights: [Double]?
    /// What earns the next weight when it is a big jump: "12 on every set earns the 40s."
    var unlock: String?
    /// The rest trial running on this lift.
    var trial: BodyTrial?

    private enum CodingKeys: String, CodingKey {
        case id, name, section, big, hinge, unit, perSide = "per_side", target, weightLabel = "weight_label",
             up, upFrom = "up_from", goalReps = "goal_reps", last, sets, repsLeft = "reps_left", note,
             coach, focusCheck = "focus_check", loads, pairedWith = "with", group,
             weights, unlock, trial
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        name = c.string(.name)
        section = c.optional(BodySection.self, .section) ?? .main
        big = c.bool(.big)
        hinge = c.bool(.hinge)
        unit = c.optional(String.self, .unit) ?? "lb"
        perSide = c.bool(.perSide)
        target = c.optional(BodyTarget.self, .target) ?? BodyTarget()
        weightLabel = c.optional(String.self, .weightLabel) ?? ""
        up = c.bool(.up)
        upFrom = c.optional(Double.self, .upFrom)
        goalReps = c.optional([Int].self, .goalReps)
        last = c.lossy(BodyLastSet.self, .last)
        sets = c.lossy(BodySet.self, .sets)
        repsLeft = c.optional(Int.self, .repsLeft)
        note = c.optional(String.self, .note)
        coach = c.optional(BodyCoach.self, .coach)
        focusCheck = c.optional(String.self, .focusCheck)
        loads = c.optional([String].self, .loads)
        pairedWith = c.optional(String.self, .pairedWith)
        group = c.optional(String.self, .group)
        weights = c.optional([Double].self, .weights)
        unlock = c.optional(String.self, .unlock)
        trial = c.optional(BodyTrial.self, .trial)
    }

    /// The sets that count toward progression; warm-up sets are left out.
    var workSets: [BodySet] { sets.filter { $0.kind == .work } }
}

/// A pain report in the finish check: 0 to 10 on one lift.
struct BodyPain: Codable, Hashable, Sendable {
    var score: Int
    var lift: String

    init(score: Int, lift: String) {
        self.score = score
        self.lift = lift
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        score = c.int(.score)
        lift = c.string(.lift)
    }

    private enum CodingKeys: String, CodingKey { case score, lift }
}

/// The "how was it" check he fills in when a workout ends.
struct BodyCheck: Codable, Hashable, Sendable {
    var effort: BodyEffort
    var back: BodyCondition
    var shoulders: BodyCondition
    var pain: BodyPain?
    var note: String

    private enum CodingKeys: String, CodingKey { case effort, back, shoulders, pain, note }

    init(effort: BodyEffort = .solid, back: BodyCondition = .fine, shoulders: BodyCondition = .fine,
         pain: BodyPain? = nil, note: String = "") {
        self.effort = effort
        self.back = back
        self.shoulders = shoulders
        self.pain = pain
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        effort = c.optional(BodyEffort.self, .effort) ?? .solid
        back = c.optional(BodyCondition.self, .back) ?? .fine
        shoulders = c.optional(BodyCondition.self, .shoulders) ?? .fine
        pain = c.optional(BodyPain.self, .pain)
        note = c.string(.note)
    }
}

/// Where something hurt mid-workout.
enum BodyPart: String, Hashable, Sendable, Codable, CaseIterable {
    case back, shoulders, other

    init(from decoder: Decoder) throws {
        self = BodyPart(rawValue: (try? decoder.singleValueContainer().decode(String.self)) ?? "") ?? .other
    }
}

/// "Something hurt", tapped during the workout: the lift that was open, where, and when
/// (`2026-11-07T09:02:00`, the phone's local time). The finish check starts from the last one.
struct BodyHurt: Codable, Hashable, Sendable {
    var lift: String
    var part: BodyPart
    var at: String

    private enum CodingKeys: String, CodingKey { case lift, part, at }

    init(lift: String, part: BodyPart, at: String) {
        self.lift = lift
        self.part = part
        self.at = at
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lift = c.string(.lift)
        part = c.optional(BodyPart.self, .part) ?? .other
        at = c.string(.at)
    }
}

/// Hulcher's note after a finished workout, written by the model a little after the save.
struct BodyCoachNote: Codable, Hashable, Sendable {
    var headline: String
    var body: [String]
    var writtenAt: String?

    private enum CodingKeys: String, CodingKey { case headline, body, writtenAt = "written_at" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        headline = c.string(.headline)
        body = c.strings(.body)
        writtenAt = c.optional(String.self, .writtenAt)
    }
}

/// A workout's heart rate from Garmin: its average and peak, and the median fall in the minute after a set
/// (`drop`, nil unless the watch recorded a strength activity).
struct BodyHeart: Decodable, Hashable, Sendable {
    let avg: Int
    let max: Int
    let drop: Int?

    private enum CodingKeys: String, CodingKey { case avg, max, drop }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        avg = try c.decode(Int.self, forKey: .avg)
        max = try c.decode(Int.self, forKey: .max)
        drop = c.optional(Int.self, .drop)
    }
}

/// A workout the app saves and reads back whole: `id` is `YYYY-MM-DD-<day>`. The server stamps
/// `phase` and `started`, and `finished` stays nil until the finish call, or until the server
/// closes a workout left open for two hours (`autoFinished`).
struct BodySession: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var day: String
    var phase: String?
    var started: String?
    var finished: String?
    /// The server closed it at his last set because he never tapped Finish: it has no check, and
    /// saving it again reopens it.
    var autoFinished = false
    var deload: Bool
    var exercises: [BodyExercise]
    /// A rough night dropped a set from each lift.
    var trimmed: Bool
    /// The hinge lifts moved to the end of the main work.
    var movedHinge: Bool
    var check: BodyCheck?
    var coachNote: BodyCoachNote?
    var note: String?
    /// Every "Something hurt" tapped during the workout, oldest first.
    var hurts: [BodyHurt] = []
    /// What Hulcher offered to change today, and his answer to each by its id (`use` or `keep`).
    var adjustments: [BodyAdjustment]?
    var adjustmentAnswers: [String: String]?
    /// His answer to "How's your body today?" before the first set.
    var bodyCheck: BodyDayCheck?
    /// The server's reading for a finished workout. Never sent back, so it stays out of `CodingKeys`.
    var heart: BodyHeart?

    private enum ReadOnlyKeys: String, CodingKey { case heart }

    private enum CodingKeys: String, CodingKey {
        case id, day, phase, started, finished, autoFinished = "auto_finished", deload, exercises, trimmed,
             movedHinge = "moved_hinge", check, coachNote = "coach_note", note, hurts, adjustments,
             adjustmentAnswers = "adjustment_answers", bodyCheck = "body_check"
    }

    init(id: String, day: String, phase: String? = nil, started: String? = nil, finished: String? = nil,
         deload: Bool = false, exercises: [BodyExercise] = [], trimmed: Bool = false,
         movedHinge: Bool = false, check: BodyCheck? = nil, coachNote: BodyCoachNote? = nil,
         note: String? = nil) {
        self.id = id
        self.day = day
        self.phase = phase
        self.started = started
        self.finished = finished
        self.deload = deload
        self.exercises = exercises
        self.trimmed = trimmed
        self.movedHinge = movedHinge
        self.check = check
        self.coachNote = coachNote
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        let rawDay = c.string(.day)
        // The id ends in the day (`2026-11-23-push`) when an older document omits `day`.
        day = rawDay.isEmpty ? String(id.dropFirst(11)) : rawDay
        phase = c.optional(String.self, .phase)
        started = c.optional(String.self, .started)
        finished = c.optional(String.self, .finished)
        autoFinished = c.bool(.autoFinished)
        deload = c.bool(.deload)
        exercises = c.lossy(BodyExercise.self, .exercises)
        trimmed = c.bool(.trimmed)
        movedHinge = c.bool(.movedHinge)
        check = c.optional(BodyCheck.self, .check)
        coachNote = c.optional(BodyCoachNote.self, .coachNote)
        note = c.optional(String.self, .note)
        hurts = c.lossy(BodyHurt.self, .hurts)
        adjustments = c.contains(.adjustments) ? c.lossy(BodyAdjustment.self, .adjustments) : nil
        adjustmentAnswers = c.optional([String: String].self, .adjustmentAnswers)
        bodyCheck = c.optional(BodyDayCheck.self, .bodyCheck)
        heart = (try? decoder.container(keyedBy: ReadOnlyKeys.self))?.optional(BodyHeart.self, .heart)
    }

    var isFinished: Bool { finished != nil }
}

// MARK: - Prescription

/// A rough night: Garmin's hours (nil when unreadable) and his rating, 1 to 5.
struct BodySleepOffer: Decodable, Hashable, Sendable {
    let hours: Double?
    let quality: Int?

    private enum CodingKeys: String, CodingKey { case hours, quality }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hours = c.optional(Double.self, .hours)
        quality = c.optional(Int.self, .quality)
    }
}

/// What the app may ask about before starting. Both are absent without a Garmin file for today.
struct BodyOffers: Decodable, Hashable, Sendable {
    let sleep: BodySleepOffer?
    /// He woke under an hour ago and the day has a hinge lift.
    let hinge: Bool
    /// How long ago he woke, when the hinge offer stands.
    let hingeMinutes: Int?

    private enum CodingKeys: String, CodingKey { case sleep, hinge, hingeMinutes = "hinge_minutes" }

    init(sleep: BodySleepOffer? = nil, hinge: Bool = false, hingeMinutes: Int? = nil) {
        self.sleep = sleep
        self.hinge = hinge
        self.hingeMinutes = hingeMinutes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sleep = c.optional(BodySleepOffer.self, .sleep)
        hinge = c.bool(.hinge)
        hingeMinutes = c.optional(Int.self, .hingeMinutes)
    }
}

/// What to lift today (`GET /api/body/prescription`). `exercises` is empty in `before` and
/// `recover`. When today's saved, unfinished session exists, the server returns it with
/// `resumed` true, which is why `trimmed`, `movedHinge`, the adjustment answers and the body check
/// are here too.
struct BodyPrescription: Decodable, Hashable, Sendable, Identifiable {
    let id: String
    let day: String
    let phase: String
    let deload: Bool
    let resumed: Bool
    let offers: BodyOffers
    let exercises: [BodyExercise]
    let trimmed: Bool
    let movedHinge: Bool
    let adjustments: [BodyAdjustment]?
    let adjustmentAnswers: [String: String]?
    let bodyCheck: BodyDayCheck?
    /// The saved workout itself when `resumed`: a draft with everything logged in it, or one that
    /// closed itself today (`finished` set, `autoFinished` true), which opens like a reopened workout.
    let saved: BodySession?

    private enum CodingKeys: String, CodingKey {
        case id, day, phase, deload, resumed, offers, exercises, trimmed, movedHinge = "moved_hinge",
             adjustments, adjustmentAnswers = "adjustment_answers", bodyCheck = "body_check"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        day = c.string(.day)
        phase = c.string(.phase)
        deload = c.bool(.deload)
        resumed = c.bool(.resumed)
        offers = c.optional(BodyOffers.self, .offers) ?? BodyOffers()
        exercises = c.lossy(BodyExercise.self, .exercises)
        trimmed = c.bool(.trimmed)
        movedHinge = c.bool(.movedHinge)
        adjustments = c.contains(.adjustments) ? c.lossy(BodyAdjustment.self, .adjustments) : nil
        adjustmentAnswers = c.optional([String: String].self, .adjustmentAnswers)
        bodyCheck = c.optional(BodyDayCheck.self, .bodyCheck)
        if resumed { saved = try? BodySession(from: decoder) } else { saved = nil }
    }
}

// MARK: - Proposals

/// What accepting a proposal changes: a weight (reset, pain), a lift to swap to, or the Monday
/// of a deload week.
struct BodyProposalChange: Decodable, Hashable, Sendable {
    let weight: Double?
    let swapTo: String?
    let week: String?

    private enum CodingKeys: String, CodingKey { case weight, swapTo = "swap_to", week }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weight = c.optional(Double.self, .weight)
        swapTo = c.optional(String.self, .swapTo)
        week = c.optional(String.self, .week)
    }
}

/// One of Hulcher's suggestions. `kind` is `reset`, `swap`, `deload` or `pain`; `status` is
/// `pending`, `accepted` or `skipped`. `why` is a list of short bullets.
struct BodyProposal: Decodable, Hashable, Sendable, Identifiable {
    let id: String
    let created: String?
    let kind: String
    let lift: String?
    let change: BodyProposalChange?
    let title: String
    let why: [String]
    let rule: String
    let status: String
    let decidedAt: String?

    private enum CodingKeys: String, CodingKey {
        case id, created, kind, lift, change, title, why, rule, status, decidedAt = "decided_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        created = c.optional(String.self, .created)
        kind = c.string(.kind)
        lift = c.optional(String.self, .lift)
        change = c.optional(BodyProposalChange.self, .change)
        title = c.string(.title)
        why = c.strings(.why)
        rule = c.string(.rule)
        status = c.optional(String.self, .status) ?? "pending"
        decidedAt = c.optional(String.self, .decidedAt)
    }

    var isPending: Bool { status == "pending" }

    /// The server no longer has the proposal pending (404) or it was already decided (409), so a
    /// decision that fails this way leaves it hidden instead of putting it back.
    static func isAlreadyDecided(_ error: Error) -> Bool {
        if case APIError.http(let status, _) = error { return status == 404 || status == 409 }
        return false
    }
}

/// The answer to finishing a workout: the closed session and any proposals the rules raised.
struct BodyFinishResult: Decodable, Hashable, Sendable {
    let session: BodySession
    let proposals: [BodyProposal]

    private enum CodingKeys: String, CodingKey { case session, proposals }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        session = try c.decode(BodySession.self, forKey: .session)
        proposals = c.lossy(BodyProposal.self, .proposals)
    }
}

// MARK: - Home

/// A finished workout in a list: "Push · Nov 23 · 52 min".
struct BodySessionSummary: Decodable, Hashable, Sendable, Identifiable {
    let id: String
    let day: String
    let label: String
    let date: String
    let minutes: Int?
    let trimmed: Bool
    /// The server closed this workout at his last set; he never tapped Finish.
    let autoFinished: Bool
    /// "Incline bench up to 150 lb" when a lift went up from its previous session.
    let highlight: String?
    let note: String?

    private enum CodingKeys: String, CodingKey {
        case id, day, label, date, minutes, trimmed, autoFinished = "auto_finished", highlight, note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        day = c.string(.day)
        label = c.string(.label)
        date = c.string(.date)
        minutes = c.optional(Int.self, .minutes)
        trimmed = c.bool(.trimmed)
        autoFinished = c.bool(.autoFinished)
        highlight = c.optional(String.self, .highlight)
        note = c.optional(String.self, .note)
    }
}

/// One lift in the next workout's preview.
struct BodyPreviewRow: Decodable, Hashable, Sendable {
    let name: String
    let weightLabel: String
    let up: Bool

    private enum CodingKeys: String, CodingKey { case name, weightLabel = "weight_label", up }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.string(.name)
        weightLabel = c.string(.weightLabel)
        up = c.bool(.up)
    }
}

/// The next workout. Nil on `BodyHome` before Re-entry starts.
struct BodyNext: Decodable, Hashable, Sendable {
    let day: String
    let label: String
    let preview: [BodyPreviewRow]

    private enum CodingKeys: String, CodingKey { case day, label, preview }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = c.string(.day)
        label = c.string(.label)
        preview = c.lossy(BodyPreviewRow.self, .preview)
    }
}

/// The week's active minutes against the weekly goal, drawn as `goal / pip` pips.
struct BodyActiveMinutes: Decodable, Hashable, Sendable {
    let minutes: Int
    let goal: Int
    /// Minutes one pip stands for.
    let pip: Int

    private enum CodingKeys: String, CodingKey { case minutes, goal, pip }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        minutes = c.optional(Int.self, .minutes) ?? 0
        goal = c.optional(Int.self, .goal) ?? 150
        pip = c.optional(Int.self, .pip) ?? 15
    }
}

/// The week, Monday to Sunday: seven ISO dates and a state per day for each row. `walked` (a day
/// of 8,000 steps or more), `yoga`, the rows' lines, `active`, and `enough` are absent from an
/// older server, which sends only `lifted` and `ran`.
struct BodyWeek: Decodable, Hashable, Sendable {
    let days: [String]
    let lifted: [BodyDayState]
    let ran: [BodyDayState]
    let walked: [BodyDayState]
    let yoga: [BodyDayState]
    /// "Push, Legs · 1 h 52 min"; nil with no workout this week.
    let liftedLabel: String?
    /// "Treadmill · 58 min" for a lone run, else the runs' time, "1 h 10 min"; nil with none to give.
    let ranLabel: String?
    /// The yoga sessions' time, "50 min"; nil with none to give.
    let yogaLabel: String?
    let active: BodyActiveMinutes?
    /// The week has its lifting days and its active minutes.
    let enough: Bool

    private enum CodingKeys: String, CodingKey {
        case days, lifted, ran, walked, yoga, liftedLabel = "lifted_label", ranLabel = "ran_label",
             yogaLabel = "yoga_label", active, enough
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        days = c.strings(.days)
        lifted = (try? c.decodeIfPresent([BodyDayState].self, forKey: .lifted)) ?? []
        ran = (try? c.decodeIfPresent([BodyDayState].self, forKey: .ran)) ?? []
        walked = (try? c.decodeIfPresent([BodyDayState].self, forKey: .walked)) ?? []
        yoga = (try? c.decodeIfPresent([BodyDayState].self, forKey: .yoga)) ?? []
        liftedLabel = c.optional(String.self, .liftedLabel)
        ranLabel = c.optional(String.self, .ranLabel)
        yogaLabel = c.optional(String.self, .yogaLabel)
        active = c.optional(BodyActiveMinutes.self, .active)
        enough = c.bool(.enough)
    }
}

/// One row of Body home's activity list: a workout of his (`kind` "lift", whose `id` is the
/// session's) or something Garmin recorded (a run, walk, yoga session or other activity).
struct BodyActivity: Decodable, Hashable, Sendable, Identifiable {
    let id: String
    let kind: String
    let label: String
    let date: String
    let minutes: Int?
    /// "4.6 mi" for a run or walk with a distance.
    let distanceLabel: String?
    /// "Garmin" for what the watch recorded; nil for his own workouts.
    let source: String?
    /// He logged this by hand, so he can take it back.
    let removable: Bool
    let trimmed: Bool
    let autoFinished: Bool
    let highlight: String?
    let note: String?

    var isLift: Bool { kind == "lift" }

    private enum CodingKeys: String, CodingKey {
        case id, kind, label, date, minutes, distanceLabel = "distance_label", source, removable, trimmed,
             autoFinished = "auto_finished", highlight, note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        kind = c.string(.kind)
        label = c.string(.label)
        date = c.string(.date)
        minutes = c.optional(Int.self, .minutes)
        distanceLabel = c.optional(String.self, .distanceLabel)
        source = c.optional(String.self, .source)
        removable = c.bool(.removable)
        trimmed = c.bool(.trimmed)
        autoFinished = c.bool(.autoFinished)
        highlight = c.optional(String.self, .highlight)
        note = c.optional(String.self, .note)
    }

    /// A finished workout as an activity row, for a server that sends no `activity` list.
    init(session: BodySessionSummary) {
        id = session.id
        kind = "lift"
        label = session.label
        date = session.date
        minutes = session.minutes
        distanceLabel = nil
        source = nil
        removable = false
        trimmed = session.trimmed
        autoFinished = session.autoFinished
        highlight = session.highlight
        note = session.note
    }
}

/// Last night, from Garmin. Absent on `BodyHome` until Garmin has synced.
struct BodyHomeSleep: Decodable, Hashable, Sendable {
    let hours: Double?
    let quality: Int?
    let bed: String?
    let wake: String?

    private enum CodingKeys: String, CodingKey { case hours, quality, bed, wake }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hours = c.optional(Double.self, .hours)
        quality = c.optional(Int.self, .quality)
        bed = c.optional(String.self, .bed)
        wake = c.optional(String.self, .wake)
    }
}

/// One lift on Body home: its next weight and a dot per work set of its last session (a dot is
/// true when that set was done at the top of its range or its goal).
struct BodyHomeLift: Decodable, Hashable, Sendable, Identifiable {
    let id: String
    let name: String
    let day: String
    /// The body part the plan tags this lift with (`chest`, `back`, ...); nil on a plan without tags.
    let muscle: String?
    let weightLabel: String
    let up: Bool
    let dots: [Bool]
    let goalReps: [Int]?
    /// The weight this lift went up from, when `up`.
    let upFrom: Double?
    /// The lift's unit (`lb`, `lb_each`, ...) when the server sends it; `upFromLabel` derives it otherwise.
    let unit: String?

    private enum CodingKeys: String, CodingKey {
        case id, name, day, muscle, weightLabel = "weight_label", up, dots, goalReps = "goal_reps", upFrom = "up_from", unit
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        name = c.string(.name)
        day = c.string(.day)
        muscle = c.optional(String.self, .muscle)
        weightLabel = c.string(.weightLabel)
        up = c.bool(.up)
        dots = (try? c.decodeIfPresent([Bool].self, forKey: .dots)) ?? []
        goalReps = c.optional([Int].self, .goalReps)
        upFrom = c.optional(Double.self, .upFrom)
        unit = c.optional(String.self, .unit)
    }

    /// "145 lb" or "42.5s": what this lift went up from, or nil when the server didn't say.
    var upFromLabel: String? {
        guard let upFrom else { return nil }
        let resolved = unit ?? (weightLabel.hasSuffix(" lb") ? "lb" : weightLabel.hasSuffix("s") ? "lb_each" : "lb")
        return BodyFormat.weightLabel(unit: resolved, weight: upFrom)
    }
}

/// Everything Body home shows (`GET /api/body/home`). `phase` is `before`, `recover`, `reentry`,
/// `build` or `newborn`; `phaseLabel` is the server's subtitle text ("Build · 6 weeks to January")
/// and `starts` ("Nov 9") is set only in `before`.
struct BodyHome: Decodable, Hashable, Sendable {
    let phase: String
    let phaseLabel: String
    let starts: String?
    let next: BodyNext?
    let week: BodyWeek
    let sleep: BodyHomeSleep?
    let lifts: [BodyHomeLift]
    let sessions: [BodySessionSummary]
    /// His workouts among what Garmin recorded, newest first; empty from an older server (`activityRows`).
    let activity: [BodyActivity]
    /// What he can log by hand ("yoga"); empty from a server that can't take it.
    let logKinds: [String]
    let proposals: [BodyProposal]
    /// Accepted weight changes still waiting for their lift's next session.
    let changes: [BodyChange]
    /// Rotation days with no finished session in 10 or more days.
    let gaps: [String]
    /// The patterns Hulcher is watching, for his card.
    let watching: [BodyWatching]

    private enum CodingKeys: String, CodingKey {
        case phase, phaseLabel = "phase_label", starts, next, week, sleep, lifts, sessions, activity,
             logKinds = "log_kinds", proposals, changes, gaps, watching
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        phase = c.string(.phase)
        phaseLabel = c.string(.phaseLabel)
        starts = c.optional(String.self, .starts)
        next = c.optional(BodyNext.self, .next)
        week = c.optional(BodyWeek.self, .week) ?? BodyWeek.empty
        sleep = c.optional(BodyHomeSleep.self, .sleep)
        lifts = c.lossy(BodyHomeLift.self, .lifts)
        sessions = c.lossy(BodySessionSummary.self, .sessions)
        activity = c.lossy(BodyActivity.self, .activity)
        logKinds = c.strings(.logKinds)
        proposals = c.lossy(BodyProposal.self, .proposals)
        changes = c.lossy(BodyChange.self, .changes)
        gaps = c.strings(.gaps)
        watching = c.lossy(BodyWatching.self, .watching)
    }
}

/// An accepted proposal's new weight, shown on home until the lift is next done: "Incline bench: 95 lb".
struct BodyChange: Decodable, Hashable, Sendable {
    let lift: String
    let name: String
    let weightLabel: String

    private enum CodingKeys: String, CodingKey { case lift, name, weightLabel = "weight_label" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lift = c.string(.lift)
        name = c.string(.name)
        weightLabel = c.string(.weightLabel)
    }
}

extension BodyWeek {
    static let empty = BodyWeek()

    private init() {
        days = []
        lifted = []
        ran = []
        walked = []
        yoga = []
        liftedLabel = nil
        ranLabel = nil
        yogaLabel = nil
        active = nil
        enough = false
    }
}

// MARK: - A lift's history

struct BodyLiftPoint: Decodable, Hashable, Sendable {
    let date: String
    let weight: Double?

    private enum CodingKeys: String, CodingKey { case date, weight }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = c.string(.date)
        weight = c.optional(Double.self, .weight)
    }
}

/// One session's estimated one-rep max from its best set, and the range that estimate could be off by.
struct BodyStrengthPoint: Decodable, Hashable, Sendable {
    let date: String
    let value: Double
    let low: Double
    let high: Double

    private enum CodingKeys: String, CodingKey { case date, value, low, high }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = c.string(.date)
        value = try c.decode(Double.self, forKey: .value)
        low = c.optional(Double.self, .low) ?? value
        high = c.optional(Double.self, .high) ?? value
    }
}

/// A lift's estimated one-rep max now, and over time. `change` is the server's words: "Up 12 lb since Nov 9",
/// or "About the same as Nov 9" when the two ranges overlap.
struct BodyStrength: Decodable, Hashable, Sendable {
    let value: Double
    let low: Double
    let high: Double
    let change: String
    let series: [BodyStrengthPoint]

    private enum CodingKeys: String, CodingKey { case value, low, high, change, series }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = try c.decode(Double.self, forKey: .value)
        low = c.optional(Double.self, .low) ?? value
        high = c.optional(Double.self, .high) ?? value
        change = c.string(.change)
        series = c.lossy(BodyStrengthPoint.self, .series)
    }
}

/// How long he rests between a lift's sets, from when he ticked them: "3:10".
struct BodyPace: Decodable, Hashable, Sendable {
    let label: String

    private enum CodingKeys: String, CodingKey { case label }

    init(from decoder: Decoder) throws {
        label = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .label)
    }
}

/// One session of a lift. `skipped` is a day the lift was in the workout and no set was ticked; it
/// has no reps.
struct BodyLiftSession: Decodable, Hashable, Sendable {
    let date: String
    let weightLabel: String
    let reps: [Int]
    let note: String?
    let skipped: Bool
    /// The usual rest between sets that day, "3:10"; nil when the sets have no times.
    let gap: String?

    private enum CodingKeys: String, CodingKey { case date, weightLabel = "weight_label", reps, note, skipped, gap }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = c.string(.date)
        weightLabel = c.string(.weightLabel)
        reps = (try? c.decodeIfPresent([Int].self, forKey: .reps)) ?? []
        note = c.optional(String.self, .note)
        skipped = c.bool(.skipped)
        gap = c.optional(String.self, .gap)
    }
}

/// One lift's detail (`GET /api/body/lift?id=`): `series` is weight over time, oldest first, and
/// `sessions` is each session's reps, newest first. `weightLabel` and `up` are the next prescription.
/// `form` is the lift's cue card, nil when it has none; `loads` the body areas it loads.
struct BodyLift: Decodable, Hashable, Sendable, Identifiable {
    let id: String
    let name: String
    let unit: String
    let weightLabel: String
    let up: Bool
    let series: [BodyLiftPoint]
    let sessions: [BodyLiftSession]
    var form: BodyForm?
    let loads: [String]
    let strength: BodyStrength?
    let pace: BodyPace?
    let trial: BodyTrial?

    private enum CodingKeys: String, CodingKey {
        case id, name, unit, weightLabel = "weight_label", up, series, sessions, form, loads, strength, pace, trial
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        name = c.string(.name)
        unit = c.optional(String.self, .unit) ?? "lb"
        weightLabel = c.string(.weightLabel)
        up = c.bool(.up)
        series = c.lossy(BodyLiftPoint.self, .series)
        sessions = c.lossy(BodyLiftSession.self, .sessions)
        form = c.optional(BodyForm.self, .form)
        loads = c.strings(.loads)
        strength = c.optional(BodyStrength.self, .strength)
        pace = c.optional(BodyPace.self, .pace)
        trial = c.optional(BodyTrial.self, .trial)
    }
}

// MARK: - The plan

/// A phase's inclusive dates as ISO strings.
struct BodyPhaseSpec: Codable, Hashable, Sendable {
    var start: String
    var end: String?

    private enum CodingKeys: String, CodingKey { case start, end }

    init(start: String, end: String? = nil) {
        self.start = start
        self.end = end
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        start = c.string(.start)
        end = c.optional(String.self, .end)
    }
}

/// A lift's load: its unit, the build and re-entry weights, and the step a bump adds. Nil
/// weights are written back as null, like plan.yaml has them.
struct BodyPlanLoad: Codable, Hashable, Sendable {
    var unit: String
    var build: Double?
    var reentry: Double?
    var increment: Double?
    /// The weights that exist for this lift (the kettlebells); kept so saving the plan does not drop them.
    var weights: [Double]?

    private enum CodingKeys: String, CodingKey { case unit, build, reentry, increment, weights }

    init(unit: String, build: Double? = nil, reentry: Double? = nil, increment: Double? = nil) {
        self.unit = unit
        self.build = build
        self.reentry = reentry
        self.increment = increment
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        unit = c.optional(String.self, .unit) ?? "lb"
        build = c.optional(Double.self, .build)
        reentry = c.optional(Double.self, .reentry)
        increment = c.optional(Double.self, .increment)
        weights = c.optional([Double].self, .weights)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(unit, forKey: .unit)
        for (value, key) in [(build, CodingKeys.build), (reentry, .reentry), (increment, .increment)] {
            if let value { try c.encode(value, forKey: key) } else { try c.encodeNil(forKey: key) }
        }
        try c.encodeIfPresent(weights, forKey: .weights)
    }
}

/// One exercise in `plan.yaml`. Exactly one of `reps`, `holdS` and `distanceYd` is set.
struct BodyPlanExercise: Codable, Hashable, Sendable, Identifiable {
    let id: String
    var name: String
    /// The body part Body home files this lift under; kept so saving the plan does not drop it.
    var muscle: String?
    var section: BodySection
    var sets: Int
    var reps: [Int]?
    var holdS: Int?
    var distanceYd: Int?
    var big: Bool
    var newborn: Bool
    var hinge: Bool
    var perSide: Bool
    var rampSets: Int?
    var goalReps: [Int]?
    var alternates: [String]?
    var alternateWeekly: String?
    var load: BodyPlanLoad
    /// The id of the lift on the same day this one is supersetted with (`with`), or nil.
    var pairedWith: String?
    /// A warm-up move's block on the workout's card ("Core", "Hips").
    var group: String?
    /// The rotation days a warm-up move belongs to; nil is every day.
    var forDays: [String]?

    private enum CodingKeys: String, CodingKey {
        case id, name, muscle, section, sets, reps, holdS = "hold_s", distanceYd = "distance_yd", big, newborn, hinge,
             perSide = "per_side", rampSets = "ramp_sets", goalReps = "goal_reps", alternates,
             alternateWeekly = "alternate_weekly", load, pairedWith = "with", group, forDays = "for_days"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        name = c.string(.name)
        muscle = c.optional(String.self, .muscle)
        section = c.optional(BodySection.self, .section) ?? .main
        sets = c.int(.sets)
        reps = c.optional([Int].self, .reps)
        holdS = c.optional(Int.self, .holdS)
        distanceYd = c.optional(Int.self, .distanceYd)
        big = c.bool(.big)
        newborn = c.bool(.newborn)
        hinge = c.bool(.hinge)
        perSide = c.bool(.perSide)
        rampSets = c.optional(Int.self, .rampSets)
        goalReps = c.optional([Int].self, .goalReps)
        alternates = c.optional([String].self, .alternates)
        alternateWeekly = c.optional(String.self, .alternateWeekly)
        load = c.optional(BodyPlanLoad.self, .load) ?? BodyPlanLoad(unit: "bw")
        pairedWith = c.optional(String.self, .pairedWith)
        group = c.optional(String.self, .group)
        forDays = c.optional([String].self, .forDays)
    }

    /// Writes only what the plan file has: flags appear when true, optional keys when set.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(muscle, forKey: .muscle)
        try c.encode(section, forKey: .section)
        try c.encode(sets, forKey: .sets)
        try c.encodeIfPresent(reps, forKey: .reps)
        try c.encodeIfPresent(holdS, forKey: .holdS)
        try c.encodeIfPresent(distanceYd, forKey: .distanceYd)
        if big { try c.encode(true, forKey: .big) }
        if newborn { try c.encode(true, forKey: .newborn) }
        if hinge { try c.encode(true, forKey: .hinge) }
        if perSide { try c.encode(true, forKey: .perSide) }
        try c.encodeIfPresent(rampSets, forKey: .rampSets)
        try c.encodeIfPresent(goalReps, forKey: .goalReps)
        try c.encodeIfPresent(alternates, forKey: .alternates)
        try c.encodeIfPresent(alternateWeekly, forKey: .alternateWeekly)
        try c.encode(load, forKey: .load)
        try c.encodeIfPresent(pairedWith, forKey: .pairedWith)
        try c.encodeIfPresent(group, forKey: .group)
        try c.encodeIfPresent(forDays, forKey: .forDays)
    }
}

/// A structured mirror of `gym/plan.yaml` (`GET` and `POST /api/body/plan`). `rotation` names
/// the days in order; `days` also holds `warmup`.
struct BodyPlan: Codable, Hashable, Sendable {
    var phases: [String: BodyPhaseSpec]
    var rotation: [String]
    var days: [String: [BodyPlanExercise]]
    /// The dumbbells his gym has, lightest first; nil when the plan doesn't say.
    var dumbbells: [Double]?

    private enum CodingKeys: String, CodingKey { case phases, rotation, days, dumbbells }

    init(phases: [String: BodyPhaseSpec] = [:], rotation: [String] = [], days: [String: [BodyPlanExercise]] = [:]) {
        self.phases = phases
        self.rotation = rotation
        self.days = days
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        phases = (try? c.decodeIfPresent([String: BodyPhaseSpec].self, forKey: .phases)) ?? [:]
        rotation = c.strings(.rotation)
        let raw = (try? c.decodeIfPresent([String: [BodyLossy<BodyPlanExercise>]].self, forKey: .days)) ?? [:]
        days = raw.mapValues { $0.compactMap(\.value) }
        dumbbells = c.optional([Double].self, .dumbbells)
    }
}
