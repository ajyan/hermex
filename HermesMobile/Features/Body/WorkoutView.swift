import SwiftUI

/// The live workout (board 2C), pushed as `.bodyWorkout(day)`, or as `.bodyReopen(id)` for a saved
/// workout opened again: the body check, the rough-night and morning-hinge offers and Hulcher's
/// adjustments, then every lift in order. The
/// open lift is a glow card with its sets; done lifts fold to their reps and upcoming ones to
/// their prescription. Ticking a lift's last set opens the next. Changes save as he goes; leaving
/// the screen or the app sends anything still waiting.
struct WorkoutView: View {
    @State private var viewModel: WorkoutViewModel
    @State private var showsFinish = false
    /// The next set on the Lock Screen; ends when this screen goes.
    @State private var activity = WorkoutLiveActivity()
    private let client: BodyDataClient
    private let onAPIError: (Error) -> Void
    /// Leaves the finished workout for the screen it started from.
    private let onDone: () -> Void
    /// Pushes a screen on the shell's stack (a lift's Form page).
    private let onOpen: (ShellPushDestination) -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(day: String?, server: URL, onAPIError: @escaping (Error) -> Void, onDone: @escaping () -> Void,
         onOpen: @escaping (ShellPushDestination) -> Void) {
        let client = APIClientBodyAdapter(apiClient: APIClient(baseURL: server))
        self.client = client
        self.onAPIError = onAPIError
        self.onDone = onDone
        self.onOpen = onOpen
        let viewModel = WorkoutViewModel(client: client, day: day, onAPIError: onAPIError)
        viewModel.holdsLandings = true
        _viewModel = State(initialValue: viewModel)
    }

    /// The saved workout `sessionID` opened again, pushed as `.bodyReopen(id)` from its page.
    init(sessionID: String, server: URL, onAPIError: @escaping (Error) -> Void, onDone: @escaping () -> Void,
         onOpen: @escaping (ShellPushDestination) -> Void) {
        let client = APIClientBodyAdapter(apiClient: APIClient(baseURL: server))
        self.client = client
        self.onAPIError = onAPIError
        self.onDone = onDone
        self.onOpen = onOpen
        let viewModel = WorkoutViewModel(client: client, sessionID: sessionID, onAPIError: onAPIError)
        viewModel.holdsLandings = true
        _viewModel = State(initialValue: viewModel)
    }

    private var paper: HermexPaper { .training }

    var body: some View {
        content
            .hxLoadSwap(viewModel.state.phase)
            .hxNavigationTitle(title, subtitle: subtitle)
            .background(Color.hxCanvas.ignoresSafeArea())
            .task { await viewModel.load() }
            .onDisappear { viewModel.saveNow() }
            // The phone sits on the bench between sets: it stays lit while the workout is on screen.
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            .hxSensoryFeedback(trigger: viewModel.beat) { _, beat in
                switch beat.kind {
                case .move: .selection
                case .set: .impact(weight: .medium)
                case .lift: .success
                }
            }
            // A finished lift's result lands, then its card folds and the next one opens.
            .task(id: viewModel.landing) {
                guard viewModel.landing != nil else { return }
                do { try await Task.sleep(for: .seconds(HXMotion.landing)) } catch { return }
                withAnimation(HXMotion.swap(reduceMotion: reduceMotion)) { viewModel.finishLanding() }
            }
            // The finish screen is the end of the sets, so the Lock Screen lets go there too.
            .onChange(of: showsFinish ? nil : viewModel.nextUp, initial: true) { _, next in
                activity.show(next, day: title)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background {
                    saveInBackground()
                } else if phase != .active {
                    viewModel.saveNow()
                }
            }
            .navigationDestination(isPresented: $showsFinish) {
                // Done leaves the workout too: it is closed, and Body home is where he lands. The
                // workout's own `dismiss` can't do it, since it only pops the finish screen on top.
                WorkoutFinishView(workout: viewModel, client: client, onAPIError: onAPIError, onDone: onDone)
            }
    }

    /// Sends what's waiting while iOS gives the app a little time in the background.
    private func saveInBackground() {
        let background = WorkoutBackgroundSave()
        background.begin()
        viewModel.saveNow()
        Task { [viewModel] in
            await viewModel.idle()
            background.end()
        }
    }

    private var title: String {
        (viewModel.session?.day ?? viewModel.day)?.capitalized ?? "Workout"
    }

    private var subtitle: String? {
        if viewModel.saveStatus == .failed { return "Not saved" }
        if viewModel.saveStatus == .finished { return "Already finished" }
        guard let session = viewModel.session else { return nil }
        return [WorkoutCopy.progress(session.exercises), WorkoutCopy.phaseLabel(session.phase, deload: session.deload)]
            .compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            HXModuleHomePlaceholder(name: "Workout")
        case .unavailable:
            ContentUnavailableView {
                Label { Text(verbatim: viewModel.sessionID == nil ? "No Body on this server" : "Workout not found") } icon: {
                    Image(systemName: "figure.strengthtraining.traditional")
                }
            } description: {
                Text(verbatim: viewModel.sessionID == nil
                    ? "This server doesn't serve Body. It needs the Body API from your hermes-webui fork."
                    : "This server doesn't have that workout any more.")
            }
        case .failed(let message):
            HXFailedView(title: "Couldn't load the workout", message: message) {
                Task { await viewModel.load() }
            }
        case .loaded(let session):
            if session.exercises.isEmpty {
                ContentUnavailableView {
                    Label { Text(verbatim: "Nothing to lift today") } icon: {
                        Image(systemName: "figure.walk")
                    }
                } description: {
                    Text(verbatim: session.phase == "recover"
                        ? "Recover week: no lifting yet. Walk, stretch, and sleep."
                        : "Lifting starts with Re-entry.")
                }
            } else {
                workout(session)
            }
        }
    }

    private func workout(_ session: BodySession) -> some View {
        ScrollViewReader { proxy in
            List {
                if viewModel.saveStatus == .failed { notSavedRow.workoutPlainRow() }
                if viewModel.saveStatus == .finished { finishedRow.workoutPlainRow() }
                if viewModel.coach.bodyCheckBanner != .hidden {
                    WorkoutBodyCheckBanner(viewModel: viewModel).workoutPlainRow()
                }
                if viewModel.sleepBanner != .hidden { sleepBanner.workoutPlainRow() }
                if viewModel.hingeBanner != .hidden { hingeBanner.workoutPlainRow() }
                ForEach(viewModel.adjustmentRows) { row in
                    WorkoutAdjustmentBanner(row: row, viewModel: viewModel)
                        .equatable()
                        .workoutPlainRow()
                }
                ForEach(Array(session.exercises.enumerated()), id: \.element.id) { index, lift in
                    let startsSection = WorkoutViewModel.startsSection(index, in: session.exercises)
                    liftRows(lift, index: index, startsSection: startsSection, in: session.exercises)
                }
                finishButton(left: WorkoutCopy.liftsLeft(session.exercises), day: session.day).workoutPlainRow()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                // The number pads have no return key: Done lands the number and puts the keyboard away.
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button { HXKeyboard.dismiss() } label: { Text(verbatim: "Done").fontWeight(.semibold) }
                }
            }
            // A resumed workout opens on its first unfinished lift, which may be far down.
            // A fresh one starts at the top, where the offers are.
            .onAppear { if viewModel.current > 0 { scrollToOpenLift(proxy, animated: false) } }
            .onChange(of: viewModel.current) { old, new in
                // Moving between the lifts of one card (a superset, the warm-up) keeps his place in it.
                guard !WorkoutViewModel.group(of: old, in: session.exercises).contains(new) else { return }
                scrollToOpenLift(proxy, animated: !reduceMotion)
            }
        }
    }

    /// The open card's header, never shared with the lift's folded row: with one id for both, the list keeps
    /// the old row on screen until the next scroll.
    private static func openID(_ lift: String) -> String { "open-\(lift)" }

    private func scrollToOpenLift(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let exercises = viewModel.session?.exercises, exercises.indices.contains(viewModel.current) else { return }
        let id = Self.openID(exercises[WorkoutViewModel.group(of: viewModel.current, in: exercises).lowerBound].id)
        if animated {
            withAnimation(HXMotion.scroll(reduceMotion: reduceMotion)) { proxy.scrollTo(id, anchor: .top) }
        } else {
            proxy.scrollTo(id, anchor: .top)
        }
    }

    @ViewBuilder
    private func liftRows(_ lift: BodyExercise, index: Int, startsSection: Bool, in exercises: [BodyExercise]) -> some View {
        let group = WorkoutViewModel.group(of: index, in: exercises)
        if startsSection, lift.section != .warmup {
            HXSectionHeader(title: WorkoutCopy.sectionTitle(lift.section))
                .padding(.top, 8)
                .workoutPlainRow()
        }
        if lift.section == .warmup {
            // The warm-up is one card too: its moves, each one tap.
            if index == group.lowerBound { warmup(group, in: exercises) }
        } else if group.count > 1, group.contains(viewModel.current) {
            // An open superset is one card, drawn once by its first lift.
            if index == group.lowerBound { pairedCard(group, in: exercises) }
        } else if index == viewModel.current {
            WorkoutCardHeader(lift: lift, openForm: openForm)
                .equatable()
                .workoutCardRow(.top)
                .id(Self.openID(lift.id))
            let next = WorkoutViewModel.nextSet(WorkoutViewModel.pairedRows(exercises, group: index...index), in: exercises)
            ForEach(Array(lift.sets.enumerated()), id: \.element.uid) { setIndex, _ in
                WorkoutSetRow(lift: lift, exercise: index, index: setIndex, viewModel: viewModel,
                              isAsked: asksRepsLeft(lift, set: setIndex), isNext: next == lift.sets[setIndex].uid)
                    .equatable()
                    .workoutCardRow(.middle)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if WorkoutViewModel.canDelete(set: setIndex, of: lift) {
                            Button(role: .destructive) {
                                viewModel.deleteSet(exercise: index, set: setIndex)
                            } label: {
                                Label { Text(verbatim: "Delete") } icon: { Image(systemName: "trash") }
                            }
                        }
                    }
                repsLeftRow(lift, index: index, set: setIndex, named: false)
            }
            cardFoot(index...index, in: exercises)
        } else if index == group.lowerBound {
            // A closed superset is one row, drawn by its first lift.
            WorkoutFoldedRow(lifts: Array(exercises[group]), index: index, viewModel: viewModel)
                .equatable()
                .workoutPlainRow()
        }
    }

    /// An open superset: one card with the lifts' sets interleaved round by round, so each pair
    /// logs back to back.
    @ViewBuilder
    private func pairedCard(_ group: ClosedRange<Int>, in exercises: [BodyExercise]) -> some View {
        let lifts = Array(exercises[group])
        let rows = WorkoutViewModel.pairedRows(exercises, group: group)
        let next = WorkoutViewModel.nextSet(rows, in: exercises)
        WorkoutPairHeader(lifts: lifts, openForm: openForm)
            .equatable()
            .workoutCardRow(.top)
            .id(Self.openID(exercises[group.lowerBound].id))
        ForEach(rows) { ref in
            let lift = exercises[ref.exercise]
            let opensRound = WorkoutViewModel.startsRound(ref, in: rows, of: exercises)
            WorkoutSetRow(lift: lift, exercise: ref.exercise, index: ref.set, viewModel: viewModel, named: true,
                          showsTag: opensRound || ref == rows.first, isAsked: asksRepsLeft(lift, set: ref.set), isNext: next == ref.id)
                .equatable()
                .padding(.top, opensRound ? WorkoutLayout.roundGap : 0)
                .workoutCardRow(.middle)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    if WorkoutViewModel.canDelete(set: ref.set, of: lift) {
                        Button(role: .destructive) {
                            viewModel.deleteSet(exercise: ref.exercise, set: ref.set)
                        } label: {
                            Label { Text(verbatim: "Delete") } icon: { Image(systemName: "trash") }
                        }
                    }
                }
            repsLeftRow(lift, index: ref.exercise, set: ref.set, named: true)
        }
        cardFoot(group, in: exercises)
    }

    /// The open card's end: the coach's question and the buttons, or, once the lift is finished, its result.
    @ViewBuilder
    private func cardFoot(_ group: ClosedRange<Int>, in exercises: [BodyExercise]) -> some View {
        if viewModel.landing == group {
            WorkoutLandingRow(results: exercises[group].map(LiftResults.result))
                .equatable()
                .workoutCardRow(.bottom)
        } else {
            ForEach(Array(group), id: \.self) { e in
                focusRow(exercises[e], index: e, named: group.count > 1)
            }
            WorkoutCardFooter(group: group, hurts: hurtLines(group, in: exercises), viewModel: viewModel)
                .equatable()
                .workoutCardRow(.bottom)
        }
    }

    /// The warm-up: open, a card of moves in their blocks; else one row that opens it.
    @ViewBuilder
    private func warmup(_ group: ClosedRange<Int>, in exercises: [BodyExercise]) -> some View {
        let first = exercises[group.lowerBound].id
        if group.contains(viewModel.current) {
            WorkoutWarmupHeader().workoutCardRow(.top).id(Self.openID(first))
            ForEach(WorkoutWarmup.blocks(exercises, group: group)) { block in
                WorkoutWarmupBlockHeader(block: block, viewModel: viewModel).equatable().workoutCardRow(.middle)
                ForEach(block.moves) { move in
                    WorkoutWarmupRow(move: move, viewModel: viewModel, openForm: openForm)
                        .equatable()
                        .workoutCardRow(.middle)
                }
            }
            WorkoutWarmupFooter(hurts: hurtLines(group, in: exercises), viewModel: viewModel)
                .equatable()
                .workoutCardRow(.bottom)
        } else {
            WorkoutWarmupFoldedRow(moves: Array(exercises[group]), index: group.lowerBound, viewModel: viewModel)
                .equatable()
                .workoutPlainRow()
        }
    }

    /// The reps-left choices are open on this set: it was just ticked and has no answer, or he is
    /// changing the one it has.
    private func asksRepsLeft(_ lift: BodyExercise, set s: Int) -> Bool {
        viewModel.askedSet(in: lift) == s && (lift.sets[s].left == nil || viewModel.changesAnswer)
    }

    /// Reps left, right under the set he just ticked. In a superset the next set is the partner's, so only
    /// a nudge or another weight is said about this lift's.
    @ViewBuilder
    private func repsLeftRow(_ lift: BodyExercise, index: Int, set s: Int, named: Bool) -> some View {
        if viewModel.askedSet(in: lift) == s, viewModel.landing == nil {
            let after = viewModel.underSet(lift, set: s, named: named)
            let asks = asksRepsLeft(lift, set: s)
            if asks || after.nudge != nil || after.next != nil || after.offer != nil {
                WorkoutRepsLeftRow(after: after, asks: asks, exercise: index, viewModel: viewModel)
                    .equatable()
                    .workoutCardRow(.middle)
            }
        }
    }

    /// The coach's question at the card's foot once the lift is done. No row when there is nothing to ask.
    @ViewBuilder
    private func focusRow(_ lift: BodyExercise, index: Int, named: Bool) -> some View {
        let after = WorkoutCoach.afterSet(lift, asked: viewModel.askedSet(in: lift), named: named).atFoot
        if !after.isEmpty {
            WorkoutEffortRow(after: after, exercise: index, viewModel: viewModel)
                .equatable()
                .workoutCardRow(.middle)
        }
    }

    private func openForm(_ liftID: String) {
        viewModel.keepOpen()
        onOpen(.bodyLiftForm(liftID))
    }

    /// The hurts logged on the open card's lifts, by their place in the session's list, for Undo.
    private func hurtLines(_ group: ClosedRange<Int>, in exercises: [BodyExercise]) -> [WorkoutHurtLine] {
        let ids = Set(exercises[group].map(\.id))
        let names = Dictionary(exercises.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return (viewModel.session?.hurts ?? []).enumerated().compactMap { index, hurt in
            guard ids.contains(hurt.lift) else { return nil }
            let name = group.count > 1 ? names[hurt.lift] : nil
            return WorkoutHurtLine(index: index, text: WorkoutFinishCopy.hurtLine(hurt, liftName: name))
        }
    }

    // MARK: Banners

    private var notSavedRow: some View {
        HXFailedView(title: "Not saved yet", message: "Your sets are kept on this phone.", style: .inline) {
            viewModel.saveNow()
        }
        .buttonStyle(.borderless)
    }

    private var finishedRow: some View {
        Text(verbatim: "This workout was already finished. Changes here aren't saved.")
            .font(AppFont.footnote())
            .foregroundStyle(Color.hxTextSecondary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    @ViewBuilder
    private var sleepBanner: some View {
        if viewModel.sleepBanner == .asking {
            WorkoutOfferBanner(
                symbol: "moon.fill", title: viewModel.sleepOffer.map(WorkoutCopy.sleepTitle) ?? "Rough night",
                question: "Drop one set from each lift? The warm-up and finisher stay.") {
                WorkoutOfferButtons(primary: "Drop a set", secondary: "Keep them all",
                                    onPrimary: { viewModel.acceptSleepOffer() }, onSecondary: { viewModel.keepAllSets() })
            }
        } else {
            WorkoutUndoLine(text: "One set dropped from each lift.") { viewModel.undoSleepOffer() }
        }
    }

    @ViewBuilder
    private var hingeBanner: some View {
        if viewModel.hingeBanner == .asking {
            WorkoutOfferBanner(
                symbol: "sunrise.fill", title: WorkoutCopy.hingeTitle(minutes: viewModel.hingeMinutes),
                question: WorkoutCopy.hingeQuestion(viewModel.hingeNames)) {
                WorkoutOfferButtons(primary: "Move to the end", secondary: "Keep the order",
                                    onPrimary: { viewModel.moveHinge() }, onSecondary: { viewModel.keepHingeOrder() })
            }
        } else {
            WorkoutUndoLine(text: "Moved to the end of the main lifts.") { viewModel.undoMoveHinge() }
        }
    }

    // MARK: Finish

    /// The screen's one action, on the canvas, so Nous blue: filled once every lift is done, and a
    /// quieter "Finish early" that counts what is left until then.
    private func finishButton(left: Int, day: String) -> some View {
        Button {
            viewModel.saveNow()
            showsFinish = true
        } label: {
            Text(verbatim: WorkoutCopy.finishLabel(left: left, day: day))
        }
        .buttonStyle(HXButtonStyle(emphasis: left == 0 ? .primary : .secondary, size: .large))
        .padding(.top, 12)
        .padding(.bottom, 24)
    }
}

// MARK: - Card slices

/// One slice of the open lift's glow card, drawn behind a List row.
struct WorkoutCardPiece: View {
    enum Position { case top, middle, bottom }
    let position: Position

    var body: some View {
        let paper = HermexPaper.training
        let top = position == .top ? HXRadius.xl : 0
        let bottom = position == .bottom ? HXRadius.xl : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                           bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous)
        // The edge hairline runs only along the card's outside: a slice's stroke reaches past its
        // open ends and is clipped there, so no line is drawn between slices. No paper shadow, since
        // each slice would cast its own across the seams.
        shape
            .fill(paper.card)
            .overlay {
                shape.strokeBorder(paper.edge, lineWidth: 0.5)
                    .padding(.top, position == .top ? 0 : -1)
                    .padding(.bottom, position == .bottom ? 0 : -1)
            }
            .clipped()
            .padding(.horizontal, WorkoutLayout.gutter)
            .padding(.top, position == .top ? WorkoutLayout.rowGap : 0)
            .padding(.bottom, position == .bottom ? WorkoutLayout.rowGap : 0)
    }
}

enum WorkoutLayout {
    /// The screen's side margin.
    static let gutter: CGFloat = 16
    /// Half the gap between folded rows.
    static let rowGap: CGFloat = 4
    /// The open card's inner side padding.
    static let cardInset: CGFloat = HXSpace.cardInset
    static let tagWidth: CGFloat = 18
    static let weightWidth: CGFloat = 64
    static let countWidth: CGFloat = 52
    static let checkSize: CGFloat = 44
    static let maxCheckSize: CGFloat = 56
    static let columnSpacing: CGFloat = 8
    /// The extra space over each round of a superset.
    static let roundGap: CGFloat = HXSpace.md
    /// A set's row: its 44 pt boxes with air between them.
    static let rowHeight: CGFloat = 56
}

extension View {
    /// A row on the screen's canvas: banners, section labels, folded lifts, Finish.
    func workoutPlainRow() -> some View {
        listRowInsets(EdgeInsets(top: WorkoutLayout.rowGap, leading: WorkoutLayout.gutter,
                                 bottom: WorkoutLayout.rowGap, trailing: WorkoutLayout.gutter))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    /// A row inside the open lift's card.
    func workoutCardRow(_ position: WorkoutCardPiece.Position) -> some View {
        let side = WorkoutLayout.gutter + WorkoutLayout.cardInset
        return listRowInsets(EdgeInsets(
            top: position == .top ? WorkoutLayout.rowGap + 16 : 0, leading: side,
            bottom: position == .bottom ? WorkoutLayout.rowGap + 14 : 0, trailing: side))
            .listRowBackground(WorkoutCardPiece(position: position))
            .listRowSeparator(.hidden)
            .environment(\.hxPaper, .training)
    }
}

// MARK: - Open card rows

/// A hurt logged on the open card, as its foot shows it.
struct WorkoutHurtLine: Equatable {
    let index: Int
    let text: String
}

/// The open card's foot: what hurt here so far, then one row of two buttons, Add a set (a round, for
/// a superset) and Something hurt. A set is removed by swiping its row.
struct WorkoutCardFooter: View, Equatable {
    let group: ClosedRange<Int>
    let hurts: [WorkoutHurtLine]
    let viewModel: WorkoutViewModel

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.group == rhs.group && lhs.hurts == rhs.hurts
    }

    private var unit: String { group.count > 1 ? "round" : "set" }

    var body: some View {
        VStack(spacing: HXSpace.sm) {
            WorkoutHurtLines(hurts: hurts, viewModel: viewModel)
            HStack(spacing: HXSpace.sm) {
                Button { viewModel.addRound(group) } label: { Text(verbatim: "Add a \(unit)").bodyTapHeight() }
                    .buttonStyle(HXButtonStyle(emphasis: .secondary))
                    .accessibilityHint(Text(verbatim: "Swipe a set to remove it"))
                WorkoutHurtButton(viewModel: viewModel)
            }
        }
        .padding(.top, HXSpace.md)
    }
}

/// What hurt on the open card so far, each with its Undo.
struct WorkoutHurtLines: View {
    let hurts: [WorkoutHurtLine]
    let viewModel: WorkoutViewModel

    var body: some View {
        ForEach(hurts, id: \.index) { hurt in
            HStack(spacing: HXSpace.md) {
                Image(systemName: "bandage.fill")
                    .foregroundStyle(HermexPaper.training.glow)
                    .accessibilityHidden(true)
                Text(verbatim: hurt.text)
                    .foregroundStyle(Color.hxTextPrimary)
                Spacer(minLength: HXSpace.sm)
                Button { viewModel.removeHurt(at: hurt.index) } label: { Text(verbatim: "Undo") }
                    .buttonStyle(.borderless)
                    .tint(HermexPaper.training.glow)
                    .frame(minHeight: 44)
                    .accessibilityLabel(Text(verbatim: "Undo \(hurt.text)"))
            }
            .font(AppFont.subheadline())
        }
    }
}

/// "Something hurt": asks where, and logs it on the open lift.
struct WorkoutHurtButton: View {
    let viewModel: WorkoutViewModel
    @State private var asksWhere = false

    var body: some View {
        Button { asksWhere = true } label: { Text(verbatim: "Something hurt").bodyTapHeight() }
            .buttonStyle(HXButtonStyle(emphasis: .secondary))
            .accessibilityHint(Text(verbatim: "Notes where and when, for the check at the end"))
            .confirmationDialog(Text(verbatim: "Where did it hurt?"), isPresented: $asksWhere, titleVisibility: .visible) {
                Button { viewModel.logHurt(.back) } label: { Text(verbatim: "Back") }
                Button { viewModel.logHurt(.shoulders) } label: { Text(verbatim: "Shoulders") }
                Button { viewModel.logHurt(.other) } label: { Text(verbatim: "Something else") }
            }
    }
}

/// A background task held while the last changes save, ended when they have or when iOS
/// runs out of time.
@MainActor
private final class WorkoutBackgroundSave {
    private var id: UIBackgroundTaskIdentifier = .invalid

    func begin() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Save workout") { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
