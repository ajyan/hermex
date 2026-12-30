import SwiftUI

// The pieces of a lift on the workout screen (board 2C). The open lift is a `training` glow card
// drawn as several List rows (header, one row per set, what it asks after a set, the footer) so each
// set can swipe to delete; `WorkoutCardPiece` (WorkoutView.swift) draws its slice of the card behind each row. Rows
// are `Equatable` on their data and act through the view model, so a tap redraws only its row.

/// The words and numbers the workout composes from a lift.
enum WorkoutCopy {
    /// "150", "42.5s", "BW", "Band", "Cable"; nil for a weighted lift with no weight yet.
    static func shortWeight(unit: String, weight: Double?) -> String? {
        switch unit {
        case "bw": "BW"
        case "band": "Band"
        case "cable": "Cable"
        case "lb_each": weight.map { "\(BodyFormat.number($0))s" }
        default: weight.map(BodyFormat.number)
        }
    }

    static func isWeighted(_ lift: BodyExercise) -> Bool {
        lift.unit == "lb" || lift.unit == "lb_each"
    }

    /// One set's count: "8", "10 s", "40 yd"; "—" when unset.
    static func count(_ value: Int?, _ measure: BodyMeasure) -> String {
        guard let value else { return "—" }
        switch measure {
        case .reps: return "\(value)"
        case .hold: return "\(value) s"
        case .distance: return "\(value) yd"
        }
    }

    /// "4 × 6–8", "3 × 10 s a side", "4 sets · Goal 8·7·6·6".
    static func scheme(_ lift: BodyExercise) -> String {
        let sets = lift.workSets.count
        if let goal = lift.goalReps, !goal.isEmpty { return "\(sets) sets · " + BodyHomeCopy.goalLabel(goal) }
        let side = lift.perSide ? " a side" : ""
        if let hold = lift.target.holdS { return "\(sets) × \(hold) s\(side)" }
        if let yards = lift.target.distanceYd { return "\(sets) × \(yards) yd\(side)" }
        if let lo = lift.target.reps?.first, let hi = lift.target.reps?.last {
            return "\(sets) × \(lo == hi ? "\(lo)" : "\(lo)–\(hi)")\(side)"
        }
        return sets == 1 ? "1 set" : "\(sets) sets"
    }

    /// An upcoming lift folded: "4 × 6–8 · 150".
    static func planLine(_ lift: BodyExercise) -> String {
        [scheme(lift), shortWeight(unit: lift.unit, weight: lift.workSets.first?.weight)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// The lifts still to finish; the warm-up isn't one.
    @MainActor static func liftsLeft(_ exercises: [BodyExercise]) -> Int {
        exercises.filter { $0.section != .warmup && !WorkoutViewModel.isComplete($0) }.count
    }

    /// The header's count: "2 of 7 lifts"; nil for an empty workout.
    @MainActor static func progress(_ exercises: [BodyExercise]) -> String? {
        let lifts = exercises.filter { $0.section != .warmup }.count
        guard lifts > 0 else { return nil }
        return "\(lifts - liftsLeft(exercises)) of \(lifts) lifts"
    }

    /// The bottom button: "Finish Push" once every lift is done, "Finish early · 3 lifts left" before.
    static func finishLabel(left: Int, day: String) -> String {
        guard left > 0 else { return day.isEmpty ? "Finish workout" : "Finish \(day.capitalized)" }
        return "Finish early · \(left) \(left == 1 ? "lift" : "lifts") left"
    }

    /// A set's last time: "145 × 8", "BW × 12", "10 s", "50 · 40 yd"; "—" when there's none.
    static func lastTime(_ lift: BodyExercise, workIndex: Int?) -> String {
        guard let workIndex, lift.last.indices.contains(workIndex) else { return "—" }
        let last = lift.last[workIndex]
        let measure = BodyMeasure(lift)
        let weight = shortWeight(unit: lift.unit, weight: last.weight)
        let count = measure.count(last).map { self.count($0, measure) }
        // Only a weight he can change is worth repeating; "BW", "Band" and "Cable" would just echo the plan.
        let parts: [String?] = [isWeighted(lift) ? weight : nil, count]
        let text = parts.compactMap { $0 }.joined(separator: measure == .reps ? " × " : " · ")
        return text.isEmpty ? "—" : text
    }

    /// "↑ 5 lb today: every set hit 8 last time."; "a dumbbell" for dumbbell lifts.
    static func upNote(_ lift: BodyExercise) -> String? {
        guard let by = upBy(lift) else { return nil }
        let each = lift.unit == "lb_each" ? " a dumbbell" : ""
        let why = lift.target.reps?.last.map { ": every set hit \($0) last time." } ?? "."
        return "↑ \(BodyFormat.number(by)) lb\(each) today\(why)"
    }

    /// "↑ 5 lb", beside the target on a superset's card; "↑ 2.5 lb each" for dumbbells.
    static func upShort(_ lift: BodyExercise) -> String? {
        upBy(lift).map { "↑ \(BodyFormat.number($0)) lb\(lift.unit == "lb_each" ? " each" : "")" }
    }

    /// What earns the next weight when it is a big jump: "12 on every set earns the 40s."
    static func unlockNote(_ lift: BodyExercise) -> String? {
        lift.unlock.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// While a rest trial runs: "Rest 3 minutes between sets: workout 2 of 3."
    static func trialNote(_ lift: BodyExercise) -> String? {
        guard let trial = lift.trial, trial.isRunning else { return nil }
        return "Rest 3 minutes between sets: workout \(trial.done + 1) of \(trial.of)."
    }

    /// How much more today's work sets weigh than last time's.
    private static func upBy(_ lift: BodyExercise) -> Double? {
        guard lift.up, let from = lift.upFrom, let to = lift.workSets.first?.weight, to > from else { return nil }
        return to - from
    }

    /// A done lift folded: its reps, "8 8 8 7", or "3 sets" for holds and carries.
    static func doneSummary(_ lift: BodyExercise) -> String {
        let done = lift.workSets.filter(\.done)
        guard BodyMeasure(lift) == .reps else { return done.count == 1 ? "1 set" : "\(done.count) sets" }
        return done.map { $0.reps.map(String.init) ?? "—" }.joined(separator: " ")
    }

    static func weightHeader(_ lift: BodyExercise) -> String {
        switch lift.unit {
        case "lb": "lb"
        case "lb_each": "lb ea"
        default: ""
        }
    }

    static func countHeader(_ measure: BodyMeasure) -> String {
        switch measure {
        case .reps: "Reps"
        case .hold: "Hold"
        case .distance: "Yards"
        }
    }

    static func sectionTitle(_ section: BodySection) -> String {
        switch section {
        case .warmup: "Warm-up"
        case .main: "Main"
        case .superset: "Superset"
        case .optional: "Optional"
        case .finisher: "Finisher"
        }
    }

    /// "W" for a warm-up set, else the work set's number.
    static func tag(_ lift: BodyExercise, set s: Int) -> String {
        guard lift.sets.indices.contains(s), lift.sets[s].kind == .work else { return "W" }
        return "\(workIndex(lift, set: s).map { $0 + 1 } ?? 1)"
    }

    /// What a done set's row says it had left: "2 left", "3+ left", or "Reps left?" while he hasn't said.
    static func repsLeft(_ set: BodySet) -> String {
        guard let left = set.left else { return "Reps left?" }
        return left >= 3 ? "3+ left" : "\(left) left"
    }

    /// The set's place among the lift's work sets, or nil for a warm-up set.
    static func workIndex(_ lift: BodyExercise, set s: Int) -> Int? {
        guard lift.sets.indices.contains(s), lift.sets[s].kind == .work else { return nil }
        return lift.sets[..<s].filter { $0.kind == .work }.count
    }

    /// "Rough night: 5h 40m, rated 2", leaving out what Garmin didn't send.
    static func sleepTitle(_ offer: BodySleepOffer) -> String {
        var parts: [String] = []
        if let hours = offer.hours {
            let minutes = Int((hours * 60).rounded())
            parts.append("\(minutes / 60)h \(String(format: "%02d", minutes % 60))m")
        }
        if let quality = offer.quality { parts.append("rated \(quality)") }
        return parts.isEmpty ? "Rough night" : "Rough night: " + parts.joined(separator: ", ")
    }

    /// "You woke 40 min ago."; "under an hour" when the server didn't say.
    static func hingeTitle(minutes: Int?) -> String {
        guard let minutes else { return "You woke under an hour ago." }
        return "You woke \(minutes) min ago."
    }

    /// "Move RDLs to the end?"; other hinge lifts by name.
    static func hingeQuestion(_ names: [String]) -> String {
        let rdl = !names.isEmpty && names.allSatisfy { $0.localizedCaseInsensitiveContains("Romanian deadlift") }
        return "Move \(rdl ? "RDLs" : ListFormatter.localizedString(byJoining: names)) to the end?"
    }

    /// A number typed into a set's box: "137.5", or "137,5" from a comma keyboard; nil when the box
    /// is empty or doesn't read as a number at or above zero.
    static func typedNumber(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(trimmed), value.isFinite, value >= 0 else { return nil }
        return value
    }

    /// The phase subtitle: "Build", "Re-entry · Deload".
    static func phaseLabel(_ phase: String?, deload: Bool) -> String? {
        let label: String? = switch phase {
        case "recover": "Recover"
        case "reentry": "Re-entry"
        case "build", "before": "Build"
        case "newborn": "Newborn mode"
        default: nil
        }
        guard deload else { return label }
        return [label, "Deload"].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Marks

/// The big square check on a set and on a warm-up move: filled when done. An open one shows its tick only
/// when it is the one to do now (`isNext`), with the full-strength edge; the rest are empty boxes.
struct WorkoutCheckMark: View {
    let done: Bool
    let size: CGFloat
    var isNext = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var paper: HermexPaper { .training }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous)
        Image(systemName: "checkmark")
            .font(AppFont.headline(weight: .bold))
            .foregroundStyle(done ? paper.onGlow : isNext ? paper.glow : Color.clear)
            .frame(width: size, height: size)
            .background(done ? paper.glow : Color.clear, in: shape)
            .overlay(shape.strokeBorder(done || isNext ? paper.glow : paper.glow.opacity(0.55), lineWidth: 1.5)) // design-drift: allow an empty mark is the ink at 55%
            .animation(HXMotion.pop(reduceMotion: reduceMotion), value: done)
            .contentShape(Rectangle())
    }
}

/// The small round mark leading a folded row: a filled check when done, an empty ring before.
struct WorkoutFoldedMark: View {
    let done: Bool

    private var paper: HermexPaper { .training }

    var body: some View {
        ZStack {
            if done {
                Circle().fill(paper.glow)
                Image(systemName: "checkmark")
                    .font(AppFont.caption2(weight: .heavy))
                    .foregroundStyle(paper.onGlow)
            } else {
                Circle().strokeBorder(Color.hxTextSecondary.opacity(0.6), lineWidth: 1.5)
            }
        }
        .frame(width: 22, height: 22)
    }
}

// MARK: - Folded lift

/// A lift that isn't open: a check and its reps when done, its prescription when still to come.
/// A superset folds into one row, as it is one card open: "Incline bench + Bench dips", with
/// each lift's prescription on the line under the names; it is done when every lift in it is.
struct WorkoutFoldedRow: View, Equatable {
    let lifts: [BodyExercise]
    /// The first lift's position: the one the row opens.
    let index: Int
    let viewModel: WorkoutViewModel

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.lifts == rhs.lifts && lhs.index == rhs.index
    }

    private var paper: HermexPaper { .training }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let done = lifts.allSatisfy { WorkoutViewModel.isComplete($0) }
        let details = lifts.map { done ? WorkoutCopy.doneSummary($0) : WorkoutCopy.planLine($0) }
        let name = lifts.map(\.name).joined(separator: " + ")
        let up = !done && lifts.contains(where: \.up)
        Button {
            // The open card folds as this one opens, in one move.
            withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { viewModel.open(exercise: index) }
        } label: {
            HStack(spacing: 10) {
                WorkoutFoldedMark(done: done)
                if lifts.count == 1 {
                    Text(verbatim: name)
                        .font(AppFont.subheadline())
                        .foregroundStyle(done ? Color.hxTextSecondary : Color.hxTextPrimary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    Text(verbatim: details.joined())
                        .font(AppFont.footnote())
                        .monospacedDigit()
                        .foregroundStyle(.hxSecondary)
                        .lineLimit(1)
                } else {
                    VStack(alignment: .leading, spacing: HXSpace.xxs) {
                        Text(verbatim: name)
                            .font(AppFont.subheadline())
                            .foregroundStyle(done ? AnyShapeStyle(.hxSecondary) : AnyShapeStyle(Color.hxTextPrimary))
                        Text(verbatim: details.joined(separator: "  +  "))
                            .font(AppFont.footnote())
                            .monospacedDigit()
                            .foregroundStyle(.hxSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                }
                if up {
                    Text(verbatim: "↑")
                        .font(AppFont.subheadline(weight: .bold))
                        .foregroundStyle(paper.glow)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .hxCard(cornerRadius: HXRadius.md)
        }
        .buttonStyle(.chatTactile(.card))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: lifts.count > 1
            ? "Superset: " + zip(lifts, details).map { "\($0.name), \($1)" }.joined(separator: "; ")
                + (done ? ", done" : up ? ", going up" : "")
            : done ? "\(name), done, \(details.joined())" : "\(name), \(details.joined())\(up ? ", going up" : "")"))
        .accessibilityHint(Text(verbatim: "Opens this lift"))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Open lift

/// The set columns' widths, growing with Dynamic Type so the pills keep their numbers readable.
struct WorkoutColumns: DynamicProperty {
    @ScaledMetric(relativeTo: .body) var tag = WorkoutLayout.tagWidth
    @ScaledMetric(relativeTo: .body) var weight = WorkoutLayout.weightWidth
    @ScaledMetric(relativeTo: .body) var count = WorkoutLayout.countWidth
    @ScaledMetric(relativeTo: .body) private var scaledCheck = WorkoutLayout.checkSize

    /// The check is already a full tap target, so it grows less than the numbers.
    var check: CGFloat { min(scaledCheck, WorkoutLayout.maxCheckSize) }
}

/// The open card's top: the name, the target and last time, why it went up, Hulcher's cue with the
/// link to the lift's Form page, and the column labels.
struct WorkoutCardHeader: View, Equatable {
    let lift: BodyExercise
    /// Opens a lift's Form page, by lift id.
    let openForm: (String) -> Void
    private var columns = WorkoutColumns()

    init(lift: BodyExercise, openForm: @escaping (String) -> Void) {
        self.lift = lift
        self.openForm = openForm
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.lift == rhs.lift }

    private var paper: HermexPaper { .training }

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.lg) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: lift.name)
                    .font(AppFont.display(style: .title2, weight: .semibold))
                    .foregroundStyle(paper.glow)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: WorkoutCopy.scheme(lift))
                    .font(AppFont.subheadline())
                    .foregroundStyle(Color.hxTextPrimary)
                if let note = WorkoutCopy.upNote(lift) {
                    Text(verbatim: note)
                        .font(AppFont.footnote())
                        .foregroundStyle(paper.glow)
                }
                if let line = WorkoutCopy.unlockNote(lift) {
                    Text(verbatim: line)
                        .font(AppFont.footnote())
                        .foregroundStyle(paper.secondaryInk)
                }
                if let line = WorkoutCopy.trialNote(lift) {
                    Text(verbatim: line)
                        .font(AppFont.footnote())
                        .foregroundStyle(paper.glow)
                }
                if let note = lift.note, !note.isEmpty {
                    Text(verbatim: note)
                        .font(AppFont.footnote())
                        .foregroundStyle(paper.secondaryInk)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            WorkoutCueBlock(lift: lift) { openForm(lift.id) }
            HStack(spacing: WorkoutLayout.columnSpacing) {
                Spacer(minLength: 0)
                Text(verbatim: WorkoutCopy.weightHeader(lift)).frame(width: columns.weight)
                Text(verbatim: WorkoutCopy.countHeader(BodyMeasure(lift))).frame(width: columns.count)
                Color.clear.frame(width: columns.check, height: 1)
            }
            .font(AppFont.caption2(weight: .bold))
            .foregroundStyle(paper.glow)
            .lineLimit(1)
            .accessibilityHidden(true)
        }
        .padding(.bottom, 4)
    }
}

/// An open superset's top: each lift's name over its target, with its Form link, then each lift's cue
/// on one line, and the units over the boxes.
struct WorkoutPairHeader: View, Equatable {
    let lifts: [BodyExercise]
    /// Opens a lift's Form page, by lift id.
    let openForm: (String) -> Void
    private var columns = WorkoutColumns()

    init(lifts: [BodyExercise], openForm: @escaping (String) -> Void) {
        self.lifts = lifts
        self.openForm = openForm
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.lifts == rhs.lifts }

    private var paper: HermexPaper { .training }

    var body: some View {
        VStack(alignment: .leading, spacing: HXSpace.lg) {
            ForEach(lifts) { lift in
                HStack(spacing: HXSpace.sm) {
                    VStack(alignment: .leading, spacing: HXSpace.xxs) {
                        Text(verbatim: lift.name)
                            .font(AppFont.display(style: .title3, weight: .semibold))
                            .foregroundStyle(paper.glow)
                            .accessibilityAddTraits(.isHeader)
                        (Text(verbatim: WorkoutCopy.scheme(lift)).foregroundColor(Color.hxTextPrimary)
                            + Text(verbatim: WorkoutCopy.upShort(lift).map { "  \($0)" } ?? "")
                            .fontWeight(.semibold).foregroundColor(paper.glow))
                            .font(AppFont.subheadline())
                            .monospacedDigit()
                        if let line = WorkoutCopy.trialNote(lift) ?? WorkoutCopy.unlockNote(lift) {
                            Text(verbatim: line)
                                .font(AppFont.footnote())
                                .foregroundStyle(paper.secondaryInk)
                        }
                    }
                    Spacer(minLength: HXSpace.sm)
                    // A lift whose cue is showing has its Form link beside the cue.
                    if let coach = lift.coach, coach.retired {
                        WorkoutFormLink(liftName: lift.name) { openForm(lift.id) }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            let cued = lifts.filter { $0.coach?.retired == false }
            if let lead = lifts.first, lead.section != .superset, lead.id == cued.first?.id {
                // A main lift heading the pair keeps its whole cue and diagram; its partners a line each.
                WorkoutCueBlock(lift: lead) { openForm(lead.id) }
                WorkoutPairCues(lifts: Array(cued.dropFirst()), openForm: openForm, leadingRule: false)
            } else {
                WorkoutPairCues(lifts: cued, openForm: openForm)
            }
            HStack(spacing: WorkoutLayout.columnSpacing) {
                Spacer(minLength: 0)
                Text(verbatim: lifts.lazy.map(WorkoutCopy.weightHeader).first { !$0.isEmpty } ?? "")
                    .frame(width: columns.weight)
                Text(verbatim: WorkoutCopy.countHeader(lifts.first.map(BodyMeasure.init) ?? .reps))
                    .frame(width: columns.count)
                Color.clear.frame(width: columns.check, height: 1)
            }
            .font(AppFont.caption2(weight: .bold))
            .foregroundStyle(paper.glow)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityHidden(true)
        }
        .padding(.bottom, 4)
    }
}

/// One set: its tag, last time, the weight and count boxes, and the 44 pt check. The row is
/// identified by the set's `uid`, so deleting a set takes its row with it. A box is a number he
/// types straight into: tapping it empties it over the old number, and the new one commits when
/// he leaves the box or ticks the set; leaving it empty keeps the old number. In a superset card
/// `named` puts the lift's name over its last time, so the interleaved rows say whose they are.
struct WorkoutSetRow: View, Equatable {
    let lift: BodyExercise
    let exercise: Int
    let index: Int
    let viewModel: WorkoutViewModel
    var named = false
    /// Its number shows. In a superset only a round's first row carries it.
    var showsTag = true
    /// Its reps-left choices are open right under it, so the row doesn't also offer them.
    var isAsked = false
    /// The set to do now: the one open row whose check stands out.
    var isNext = false

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.exercise == rhs.exercise && lhs.index == rhs.index && lhs.row == rhs.row && lhs.named == rhs.named
            && lhs.tag == rhs.tag && lhs.lastTime == rhs.lastTime && lhs.lift.unit == rhs.lift.unit
            && lhs.lift.target == rhs.lift.target && lhs.lift.name == rhs.lift.name && lhs.isAsked == rhs.isAsked
            && lhs.isNext == rhs.isNext && lhs.showsTag == rhs.showsTag
    }

    private enum Field: Hashable { case weight, count }
    @FocusState private var focus: Field?
    /// What he has typed into the focused box so far.
    @State private var draft = ""
    private var columns = WorkoutColumns()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    init(lift: BodyExercise, exercise: Int, index: Int, viewModel: WorkoutViewModel, named: Bool = false,
         showsTag: Bool = true, isAsked: Bool = false, isNext: Bool = false) {
        self.lift = lift
        self.exercise = exercise
        self.index = index
        self.viewModel = viewModel
        self.named = named
        self.showsTag = showsTag
        self.isAsked = isAsked
        self.isNext = isNext
    }

    private var paper: HermexPaper { .training }
    private var row: BodySet { lift.sets[index] }
    private var tag: String { WorkoutCopy.tag(lift, set: index) }
    private var lastTime: String { WorkoutCopy.lastTime(lift, workIndex: WorkoutCopy.workIndex(lift, set: index)) }
    private var measure: BodyMeasure { BodyMeasure(lift) }
    private var isWarm: Bool { row.kind == .warm }
    /// A done set says how many reps it had left, and a tap there changes it.
    private var showsLeft: Bool {
        row.done && row.kind == .work && !isAsked && WorkoutCoach.asksRepsLeft(lift)
    }

    /// The row's one quiet line: what to beat until the set is done, then what it had left.
    private var detail: String? {
        if isWarm { return "Warm-up" }
        if showsLeft { return WorkoutCopy.repsLeft(row) }
        return lastTime == "—" ? nil : "Last \(lastTime)"
    }

    private func askAgain() {
        withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) {
            viewModel.askRepsLeft(exercise: exercise, set: index)
        }
    }

    private var setName: String {
        if isWarm { return named ? "\(lift.name) warm-up set" : "Warm-up set" }
        return named ? "\(lift.name) set \(tag)" : "Set \(tag)"
    }

    var body: some View {
        // At accessibility sizes the words take a line of their own over the boxes.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
            : AnyLayout(HStackLayout(spacing: WorkoutLayout.columnSpacing))
        layout {
            words
            HStack(spacing: WorkoutLayout.columnSpacing) {
                if WorkoutCopy.isWeighted(lift) { weightBox } else { weightLabel }
                countBox
                check
            }
        }
        .padding(.vertical, HXSpace.xs)
        .frame(minHeight: WorkoutLayout.rowHeight)
        .onChange(of: focus) { old, new in
            if new != nil { viewModel.keepOpen() }
            if let old { commit(old) }
            draft = ""
        }
    }

    /// The round, the lift in a superset, and the quiet line. One view whether or not it can be tapped, so the name slides up for the answer instead of redrawing.
    private var words: some View {
        Button(action: askAgain) { wordsLabel }
            .buttonStyle(.hxPress(.row))
            .allowsHitTesting(showsLeft)
            .accessibilityLabel(Text(verbatim: spokenWords))
            .accessibilityHint(Text(verbatim: showsLeft ? "Says how many reps you had left" : ""))
            .accessibilityRemoveTraits(showsLeft ? [] : .isButton)
    }

    private var spokenWords: String {
        "\(setName), last time \(lastTime)" + (showsLeft && row.left != nil ? ", \(WorkoutCopy.repsLeft(row))" : "")
    }

    private var wordsLabel: some View {
        HStack(spacing: WorkoutLayout.columnSpacing) {
            Text(verbatim: showsTag && !isWarm ? tag : "")
                .font(AppFont.subheadline(weight: .bold))
                .foregroundStyle(paper.glow)
                .frame(width: columns.tag, alignment: .leading)
            VStack(alignment: .leading, spacing: HXSpace.xxs) {
                if named {
                    Text(verbatim: lift.name)
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(Color.hxTextPrimary)
                }
                if let detail {
                    Text(verbatim: detail)
                        .font(named ? AppFont.caption() : AppFont.subheadline())
                        .fontWeight(showsLeft ? .semibold : nil)
                        .monospacedDigit()
                        .foregroundStyle(showsLeft ? paper.glow : paper.secondaryInk)
                        .id(showsLeft)
                        .transition(HXMotion.foldInTransition(reduceMotion: reduceMotion))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: WorkoutLayout.checkSize)
        .contentShape(Rectangle())
    }

    private var weightText: String {
        WorkoutCopy.shortWeight(unit: lift.unit, weight: row.weight)
            .map { lift.unit == "lb_each" ? String($0.dropLast()) : $0 } ?? "—"
    }

    private var countText: String {
        WorkoutCopy.count(measure.count(row), measure).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// Bodyweight, band and cable lifts have nothing to change: plain text where the box would be, so
    /// it doesn't look tappable.
    private var weightLabel: some View {
        Text(verbatim: weightText)
            .font(AppFont.subheadline())
            .foregroundStyle(paper.secondaryInk)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: columns.weight)
            .accessibilityLabel(Text(verbatim: "\(setName), \(BodyFormat.weightLabel(unit: lift.unit, weight: nil))"))
    }

    private var weightBox: some View {
        numberBox(.weight, shown: weightText, width: columns.weight,
                  label: "\(setName) weight, pounds\(lift.unit == "lb_each" ? " a dumbbell" : "")")
    }

    private var countBox: some View {
        numberBox(.count, shown: countText, width: columns.count,
                  label: "\(setName) \(WorkoutCopy.countHeader(measure).lowercased())")
    }

    private var check: some View {
        Button {
            // A number still being typed belongs to this set: land it before the tick.
            if let focus { commit(focus) }
            focus = nil
            // One move: the reps-left row opens under the set, and a finished lift folds as the
            // next one opens.
            withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) {
                viewModel.toggle(exercise: exercise, set: index)
            }
        } label: {
            WorkoutCheckMark(done: row.done, size: columns.check, isNext: isNext)
        }
        .buttonStyle(.hxPress(.row))
        .accessibilityLabel(Text(verbatim: row.done ? "\(setName) done" : "Mark \(setName.lowercased()) done"))
    }

    /// A 44 pt tall number box, as wide as its column, typed into in place. The set's number shows
    /// until he types, dimmed while the box has focus; the focused box wears the glow edge.
    private func numberBox(_ field: Field, shown: String, width: CGFloat, label: String) -> some View {
        let isFocused = focus == field
        let shape = RoundedRectangle(cornerRadius: HXRadius.sm, style: .continuous)
        let text = Binding(get: { focus == field ? draft : "" }, set: { if focus == field { draft = $0 } })
        return ZStack {
            if !isFocused || draft.isEmpty {
                Text(verbatim: shown)
                    .foregroundStyle(isFocused ? Color.hxTextSecondary : Color.hxTextPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                    // A number that carries from an earlier set rolls down the card, one set after another.
                    .animation(HXMotion.swap(reduceMotion: reduceMotion)?.delay(Double(index) * HXMotion.rowStagger), value: shown)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            // No prompt: the label would otherwise show as a placeholder behind the number.
            TextField(text: text, prompt: Text(verbatim: "")) { Text(verbatim: label) }
                .keyboardType(field == .weight ? .decimalPad : .numberPad)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.hxTextPrimary)
                .focused($focus, equals: field)
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityValue(Text(verbatim: shown))
        }
        .font(AppFont.body(weight: .semibold))
        .monospacedDigit()
        .padding(.horizontal, 4)
        .frame(width: width)
        .frame(minHeight: 44)
        .background(Color.hxCanvas, in: shape)
        .overlay(shape.strokeBorder(isFocused ? paper.glow : Color.hxSeparator, lineWidth: isFocused ? 1.5 : 0.5))
        .contentShape(Rectangle())
        .onTapGesture { focus = field }
    }

    /// Lands what was typed into `field`. An empty or unreadable box changes nothing.
    private func commit(_ field: Field) {
        guard let value = WorkoutCopy.typedNumber(draft) else { return }
        switch field {
        case .weight:
            if value != row.weight { viewModel.setWeight(value, exercise: exercise, set: index) }
        case .count:
            let count = Int(value.rounded())
            if count != measure.count(row) { viewModel.setReps(count, exercise: exercise, set: index) }
        }
    }
}
