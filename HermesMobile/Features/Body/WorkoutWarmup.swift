import SwiftUI

// The warm-up on the workout screen: one card of moves in blocks ("Core", then the muscles the day
// trains). A move is one tap however many sets it holds, a block is one tap too, and the lifts are one
// tap away whether or not he did every move.

/// One move as its row draws it.
struct WorkoutWarmupMove: Equatable, Identifiable {
    /// Its place in the session's `exercises`.
    let index: Int
    let lift: BodyExercise
    let done: Bool

    var id: String { lift.id }
}

/// Moves under one title, in the plan's order.
struct WorkoutWarmupBlock: Equatable, Identifiable {
    let title: String
    let moves: [WorkoutWarmupMove]

    var id: String { moves.first?.id ?? title }
    var isDone: Bool { moves.allSatisfy(\.done) }
}

@MainActor
enum WorkoutWarmup {
    /// The warm-up's moves split where the server's `group` changes; moves without one are "Moves".
    static func blocks(_ exercises: [BodyExercise], group: ClosedRange<Int>) -> [WorkoutWarmupBlock] {
        var out: [(title: String, moves: [WorkoutWarmupMove])] = []
        for e in group {
            let lift = exercises[e]
            let title = lift.group ?? "Moves"
            if out.last?.title != title { out.append((title, [])) }
            out[out.count - 1].moves.append(WorkoutWarmupMove(index: e, lift: lift, done: WorkoutViewModel.isComplete(lift)))
        }
        return out.map { WorkoutWarmupBlock(title: $0.title, moves: $0.moves) }
    }

    /// What a move asks for: "60 s", "30 s a side", "12 reps", "6 reps a side"; more than one set keeps
    /// the lifts' wording, "3 × 10 s".
    static func dose(_ lift: BodyExercise) -> String {
        guard lift.workSets.count == 1 else { return WorkoutCopy.scheme(lift) }
        let side = lift.perSide ? " a side" : ""
        if let hold = lift.target.holdS { return "\(hold) s\(side)" }
        if let reps = lift.target.reps?.last { return "\(reps) reps\(side)" }
        return WorkoutCopy.scheme(lift)
    }

    /// The closed warm-up as VoiceOver says it; the row draws a pip a move: "6 moves", "4 of 6", "Done".
    static func summary(_ moves: [BodyExercise]) -> String {
        let done = moves.filter { WorkoutViewModel.isComplete($0) }.count
        if done == moves.count { return "Done" }
        return done == 0 ? "\(moves.count) \(moves.count == 1 ? "move" : "moves")" : "\(done) of \(moves.count)"
    }
}

/// The open warm-up card's top.
struct WorkoutWarmupHeader: View {
    var body: some View {
        Text(verbatim: "Warm-up")
            .font(AppFont.display(style: .title2, weight: .semibold))
            .foregroundStyle(HermexPaper.training.glow)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A block's title, and one button for the whole block.
struct WorkoutWarmupBlockHeader: View, Equatable {
    let block: WorkoutWarmupBlock
    let viewModel: WorkoutViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.block == rhs.block }

    private var paper: HermexPaper { .training }

    var body: some View {
        HStack(spacing: HXSpace.sm) {
            HXSectionHeader(title: block.title)
            Button {
                withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) {
                    viewModel.setMoves(block.moves.map(\.index), done: !block.isDone)
                }
            } label: {
                Text(verbatim: block.isDone ? "Clear" : "Check all")
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(paper.glow)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.row))
            .accessibilityLabel(Text(verbatim: "\(block.isDone ? "Clear" : "Check all"), \(block.title)"))
        }
        .padding(.top, HXSpace.sm)
    }
}

/// One move: its name, its dose, its Form page (which has the cue), and the check. The whole row but the Form button ticks it.
struct WorkoutWarmupRow: View, Equatable {
    let move: WorkoutWarmupMove
    let viewModel: WorkoutViewModel
    let openForm: (String) -> Void
    private var columns = WorkoutColumns()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(move: WorkoutWarmupMove, viewModel: WorkoutViewModel, openForm: @escaping (String) -> Void) {
        self.move = move
        self.viewModel = viewModel
        self.openForm = openForm
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.move == rhs.move }

    private var paper: HermexPaper { .training }

    var body: some View {
        HStack(spacing: HXSpace.sm) {
            Button(action: toggle) {
                VStack(alignment: .leading, spacing: HXSpace.xxs) {
                    Text(verbatim: move.lift.name)
                        .font(AppFont.body(weight: .semibold))
                        .foregroundStyle(Color.hxTextPrimary)
                    Text(verbatim: WorkoutWarmup.dose(move.lift))
                        .font(AppFont.footnote())
                        .foregroundStyle(paper.secondaryInk)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: WorkoutLayout.checkSize, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.hxPress(.row))
            .accessibilityLabel(Text(verbatim: "\(move.lift.name), \(WorkoutWarmup.dose(move.lift))"))
            .accessibilityValue(Text(verbatim: move.done ? "Done" : "Not done"))
            if move.lift.coach != nil {
                Button { openForm(move.lift.id) } label: {
                    Image(systemName: "info.circle")
                        .font(AppFont.body())
                        .foregroundStyle(paper.glow)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hxPress(.icon))
                .accessibilityLabel(Text(verbatim: "Form for \(move.lift.name)"))
            }
            Button(action: toggle) { WorkoutCheckMark(done: move.done, size: columns.check, isNext: false) }
                .buttonStyle(.hxPress(.row))
                .hxSensoryFeedback(.success, trigger: move.done) { old, new in !old && new }
                .accessibilityHidden(true)
        }
        .padding(.vertical, HXSpace.xs)
        .frame(minHeight: WorkoutLayout.rowHeight)
    }

    private func toggle() {
        withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) {
            viewModel.setMoves([move.index], done: !move.done)
        }
    }
}

/// The open warm-up card's foot: what hurt so far, the way on to the lifts, and Something hurt.
struct WorkoutWarmupFooter: View, Equatable {
    let hurts: [WorkoutHurtLine]
    let viewModel: WorkoutViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.hurts == rhs.hurts }

    var body: some View {
        VStack(spacing: HXSpace.sm) {
            WorkoutHurtLines(hurts: hurts, viewModel: viewModel)
            HStack(spacing: HXSpace.sm) {
                Button {
                    withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { viewModel.startLifting() }
                } label: { Text(verbatim: "Start lifting").bodyTapHeight() }
                    .buttonStyle(HXButtonStyle(emphasis: .secondary))
                    .accessibilityHint(Text(verbatim: "Opens the first lift and leaves the rest of the warm-up"))
                WorkoutHurtButton(viewModel: viewModel)
            }
        }
        .padding(.top, HXSpace.md)
    }
}

/// The warm-up when a lift is open: one row that opens it again.
struct WorkoutWarmupFoldedRow: View, Equatable {
    let moves: [BodyExercise]
    /// The first move's position: the one the row opens.
    let index: Int
    let viewModel: WorkoutViewModel

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.moves == rhs.moves && lhs.index == rhs.index }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let done = moves.allSatisfy { WorkoutViewModel.isComplete($0) }
        let summary = WorkoutWarmup.summary(moves)
        Button {
            withAnimation(HXMotion.disclosure(reduceMotion: reduceMotion)) { viewModel.open(exercise: index) }
        } label: {
            HStack(spacing: HXSpace.md) {
                WorkoutFoldedMark(done: done)
                Text(verbatim: "Warm-up")
                    .font(AppFont.subheadline())
                    .foregroundStyle(done ? AnyShapeStyle(.hxSecondary) : AnyShapeStyle(Color.hxTextPrimary))
                Spacer(minLength: HXSpace.sm)
                HStack(spacing: HXSpace.xs) {
                    ForEach(moves) { BodySetPip(state: WorkoutViewModel.isComplete($0) ? .hit : .notDone) }
                }
            }
            .padding(.horizontal, HXSpace.md)
            .padding(.vertical, HXSpace.sm)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .hxCard(cornerRadius: HXRadius.md)
        }
        .buttonStyle(.hxPress(.card))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "Warm-up, \(summary)"))
        .accessibilityHint(Text(verbatim: "Opens the warm-up"))
        .accessibilityAddTraits(.isButton)
    }
}
