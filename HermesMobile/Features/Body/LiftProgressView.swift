import Charts
import SwiftUI

/// One lift's page (board 3), pushed as `.bodyLift(id)` from a lift row on Body home: its working
/// weight as a step line, the way to its Form page when it has a cue card, and every session with
/// its weight and reps, or "Skipped" for a day no set was ticked.
struct LiftProgressView: View {
    @State private var viewModel: LiftProgressViewModel

    init(id: String, server: URL, onAPIError: @escaping (Error) -> Void) {
        let client = APIClientBodyAdapter(apiClient: APIClient(baseURL: server))
        _viewModel = State(initialValue: LiftProgressViewModel(client: client, id: id, onAPIError: onAPIError))
    }

    private var paper: HermexPaper { .training }
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content
            .hxLoadSwap(viewModel.state.phase)
            .hxNavigationTitle(title, subtitle: viewModel.subtitle)
            .background(Color.hxCanvas.ignoresSafeArea())
            .toolbar {
                if case .loaded = viewModel.state {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink(value: ShellPushDestination.bodyPlan) {
                            Image(systemName: "pencil")
                        }
                        .accessibilityLabel(Text(verbatim: "Edit in the plan"))
                    }
                }
            }
            .task { await viewModel.load() }
    }

    private var title: String {
        if case .loaded(let lift) = viewModel.state, !lift.name.isEmpty { return lift.name }
        return "Lift"
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .loading:
            HXModuleHomePlaceholder(name: "Lift", paper: .training)
        case .unavailable:
            ContentUnavailableView {
                Label { Text(verbatim: "Lift not found") } icon: { Image(systemName: "figure.strengthtraining.traditional") }
            } description: {
                Text(verbatim: "This server doesn't have a lift with that name. It may have been removed from the plan.")
            }
        case .failed(let message):
            HXFailedView(title: "Couldn't load this lift", message: message) {
                Task { await viewModel.load() }
            }
        case .loaded(let lift):
            ScrollView {
                VStack(alignment: .leading, spacing: HXSpace.lg) {
                    workingWeight(lift)
                    if let strength = lift.strength { estimatedMax(strength, lift: lift) }
                    if lift.pace != nil || lift.trial != nil { rest(lift) }
                    if lift.form != nil { formRow(lift) }
                    sessions(lift)
                }
                .padding(HXSpace.lg)
                .adaptiveReadableContent(maxWidth: AdaptiveReadableContentWidth.secondaryDestination)
            }
            .refreshable { await viewModel.load() }
        }
    }

    // MARK: Working weight

    private func workingWeight(_ lift: BodyLift) -> some View {
        let points = LiftProgressCopy.weighted(lift.series)
        return HXCard(.glow(paper), spacing: 12) {
            Text(verbatim: "Working weight")
                .font(AppFont.caption(weight: .semibold))
                .foregroundStyle(paper.glow)
        } content: {
            Text(verbatim: lift.weightLabel)
                .font(AppFont.display(style: .largeTitle, weight: .semibold))
                .foregroundStyle(paper.glow)
                .accessibilityLabel(Text(verbatim: lift.up ? "\(lift.weightLabel), going up next time" : lift.weightLabel))
            if let change = LiftProgressCopy.change(lift.series, unit: lift.unit) {
                Text(verbatim: change)
                    .font(AppFont.subheadline())
                    .foregroundStyle(Color.hxTextPrimary)
            }
            if !points.isEmpty { stepLine(points, lift: lift).padding(.top, HXSpace.md) }
        } footer: {
            EmptyView()
        }
    }

    /// The weight at each session, held until the next one changes it.
    private func stepLine(_ points: [(date: Date, weight: Double)], lift: BodyLift) -> some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                LineMark(x: .value("Date", point.date), y: .value("Weight", point.weight))
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(paper.glow)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineJoin: .round))
                PointMark(x: .value("Date", point.date), y: .value("Weight", point.weight))
                    .foregroundStyle(paper.glow)
                    .symbolSize(44)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(AppFont.caption2())
                    .foregroundStyle(paper.secondaryInk)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4])).foregroundStyle(paper.edge)
                AxisValueLabel().font(AppFont.caption2()).foregroundStyle(paper.secondaryInk)
            }
        }
        .chartPlotStyle { $0.mask { drawing } }
        .frame(height: 150)
        .onAppear { draw() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: LiftProgressCopy.chartSummary(lift.series, unit: lift.unit)))
    }

    /// What has been drawn of a chart so far: it opens from the first session to the newest, once. It reaches
    /// past the plot's edges, so the points on them aren't cut.
    private var drawing: some View {
        Rectangle()
            .padding(-HXSpace.sm)
            .scaleEffect(x: drawn ? 1 : 0, anchor: .leading)
    }

    private func draw() {
        guard !drawn else { return }
        withAnimation(HXMotion.draw(reduceMotion: reduceMotion, delay: HXMotion.settle)) { drawn = true }
    }

    // MARK: Estimated max

    /// The most he could likely lift once, from each session's best set, inside the range it could be off by.
    private func estimatedMax(_ strength: BodyStrength, lift: BodyLift) -> some View {
        VStack(alignment: .leading, spacing: HXSpace.sm) {
            HXSectionHeader(title: "Estimated max")
            VStack(alignment: .leading, spacing: HXSpace.lg) {
                VStack(alignment: .leading, spacing: HXSpace.xxs) {
                    HStack(alignment: .firstTextBaseline, spacing: HXSpace.sm) {
                        Text(verbatim: LiftProgressCopy.pounds(strength.value, unit: lift.unit))
                            .font(AppFont.display(style: .title2, weight: .semibold))
                            .foregroundStyle(Color.hxTextPrimary)
                        Text(verbatim: LiftProgressCopy.range(strength))
                            .font(AppFont.footnote())
                            .monospacedDigit()
                            .foregroundStyle(.hxSecondary)
                    }
                    Text(verbatim: strength.change)
                        .font(AppFont.subheadline())
                        .foregroundStyle(.hxSecondary)
                }
                strengthLine(LiftProgressCopy.strengthPoints(strength.series))
            }
            .padding(HXSpace.cardInset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .hxCard()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: LiftProgressCopy.strengthSpoken(strength, unit: lift.unit)))
        }
    }

    private func strengthLine(_ points: [LiftProgressCopy.StrengthMark]) -> some View {
        Chart(points) { point in
            AreaMark(x: .value("Date", point.date), yStart: .value("Low", point.low), yEnd: .value("High", point.high))
                .foregroundStyle(paper.wash)
            LineMark(x: .value("Date", point.date), y: .value("Estimate", point.value))
                .foregroundStyle(paper.glow)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(AppFont.caption2())
                    .foregroundStyle(.hxSecondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 4])).foregroundStyle(Color.hxSeparator)
                AxisValueLabel().font(AppFont.caption2()).foregroundStyle(.hxSecondary)
            }
        }
        .chartPlotStyle { $0.mask { drawing } }
        .frame(height: 120)
        .onAppear { draw() }
    }

    // MARK: Rest

    /// How long he rests between sets, read from when he ticks them, and the rest trial on this lift.
    private func rest(_ lift: BodyLift) -> some View {
        VStack(alignment: .leading, spacing: HXSpace.sm) {
            HStack {
                Text(verbatim: "Rest between sets")
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(Color.hxTextPrimary)
                Spacer(minLength: HXSpace.sm)
                if let pace = lift.pace {
                    Text(verbatim: pace.label)
                        .font(AppFont.subheadline(weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.hxTextPrimary)
                }
            }
            if let trial = lift.trial {
                if let verdict = trial.verdict {
                    Text(verbatim: verdict)
                        .font(AppFont.subheadline())
                        .foregroundStyle(Color.hxTextPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack {
                        Text(verbatim: "Testing 3 minutes")
                            .font(AppFont.subheadline())
                            .foregroundStyle(.hxSecondary)
                        Spacer(minLength: HXSpace.sm)
                        BodyPipRow(states: (0..<max(trial.of, 0)).map { $0 < trial.done ? .hit : .notDone })
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "Testing 3 minutes of rest: \(trial.done) of \(trial.of) workouts done"))
                }
            }
        }
        .padding(HXSpace.cardInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hxCard()
    }

    // MARK: Form

    /// Opens the lift's Form page: setup, cues, and what goes wrong.
    private func formRow(_ lift: BodyLift) -> some View {
        NavigationLink(value: ShellPushDestination.bodyLiftForm(lift.id)) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Form")
                        .font(AppFont.subheadline(weight: .semibold))
                        .foregroundStyle(Color.hxTextPrimary)
                    Text(verbatim: "Setup, cues, and what goes wrong")
                        .font(AppFont.caption())
                        .foregroundStyle(.hxSecondary)
                }
                Spacer(minLength: 8)
                BodyChevron()
            }
            .padding(.horizontal, HXSpace.cardInset)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
            .hxCard()
        }
        .buttonStyle(.chatTactile(.card))
        .accessibilityHint(Text(verbatim: "Opens this lift's form page"))
    }

    // MARK: Sessions

    private func sessions(_ lift: BodyLift) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HXSectionHeader(title: "Sessions")
            if lift.sessions.isEmpty {
                Text(verbatim: "No sessions yet. They'll show here once you've finished a workout with this lift.")
                    .font(AppFont.subheadline())
                    .foregroundStyle(Color.hxTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(HXSpace.cardInset)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hxCard()
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(lift.sessions.enumerated()), id: \.element.date) { offset, session in
                        if offset > 0 { PrepRowDivider().padding(.leading, 14) }
                        sessionRow(session)
                    }
                }
                .hxCard()
            }
        }
    }

    private func sessionRow(_ session: BodyLiftSession) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: BodyHomeCopy.sessionDate(session.date))
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(Color.hxTextPrimary)
                Spacer(minLength: 8)
                if let note = session.note, !note.isEmpty {
                    Text(verbatim: note)
                        .font(AppFont.footnote())
                        .foregroundStyle(Color.hxTextSecondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            if session.skipped {
                Text(verbatim: "Skipped")
                    .font(AppFont.footnote())
                    .foregroundStyle(.hxSecondary)
            } else {
                FlowRow(spacing: 6) {
                    HXChip(paper: paper, label: session.weightLabel)
                    ForEach(Array(session.reps.enumerated()), id: \.offset) { _, reps in
                        HXChip(paper: paper, label: String(reps))
                            .monospacedDigit()
                    }
                    if let gap = session.gap {
                        Text(verbatim: "\(gap) rest")
                            .font(AppFont.footnote())
                            .monospacedDigit()
                            .foregroundStyle(.hxSecondary)
                            .padding(.vertical, HXSpace.xs)
                    }
                }
            }
        }
        .padding(.horizontal, HXSpace.cardInset)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: LiftProgressCopy.sessionSummary(session)))
    }
}
