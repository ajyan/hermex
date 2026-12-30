import SwiftUI

/// One work set as a 10 pt pip in the training glow: filled when it was done at its goal, a glow
/// ring when it was done short of it, and an empty ring when it wasn't done (a separator ring on a
/// neutral card, the paper's edge on a glow or wash card, where a separator would vanish). The lift-by-lift
/// results draw all three; Body home's lift rows get a yes or no per set from the server, so
/// theirs are filled or a glow ring. Hulcher's focus and watching pips are the same three marks;
/// the focus pips beside a cue are 8 pt.
struct BodySetPip: View {
    let state: LiftPip
    var size: CGFloat = 10
    @Environment(\.hxPaper) private var paper

    var body: some View {
        // Body's glow, or the card's own on a review card in another paper.
        let glow = (paper ?? .training).glow
        Circle()
            .strokeBorder(state == .notDone ? (paper?.edge ?? Color.hxSeparator) : glow, lineWidth: 1.5)
            .background(Circle().fill(state == .hit ? glow : Color.clear))
            .frame(width: size, height: size)
    }
}

/// One session's sets as a row of pips. With a `delay` they land one after another, once, when the row first
/// shows: each on its place, or rising `rise` points from the row under it (last time's).
struct BodyPipRow: View {
    let states: [LiftPip]
    var delay: Double?
    var rise: CGFloat = 0
    @State private var landed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = landed || delay == nil
        HStack(spacing: 5) {
            ForEach(Array(states.enumerated()), id: \.offset) { index, state in
                BodySetPip(state: state)
                    .scaleEffect(shown ? 1 : 0.4)
                    .offset(y: shown ? 0 : rise)
                    .opacity(shown ? 1 : 0)
                    .animation(HXMotion.pop(reduceMotion: reduceMotion, delay: (delay ?? 0) + Double(index) * HXMotion.rowStagger),
                               value: landed)
            }
        }
        .onAppear { landed = true }
    }
}

/// How a lift compares with the time before: an arrow and words, up in the training glow, down or the same in
/// secondary text.
struct LiftChangeLabel: View {
    let change: LiftChange

    var body: some View {
        HStack(spacing: 3) {
            if let up = change.isUp {
                Image(systemName: up ? "arrow.up" : "arrow.down")
                    .font(AppFont.caption2(weight: .semibold))
            }
            Text(verbatim: change.words)
        }
        .foregroundStyle(change.isUp == true ? AnyShapeStyle(HermexPaper.training.glow) : AnyShapeStyle(.hxSecondary))
    }
}

/// The open card's foot in the moment a lift is finished: its sets landing as pips, and how it compares with
/// last time. A superset gets a row per lift, led by its name.
struct WorkoutLandingRow: View, Equatable {
    let results: [LiftResult]

    @Environment(\.dynamicTypeSize) private var typeSize

    static func == (a: Self, b: Self) -> Bool { a.results == b.results }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: HXSpace.md) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { offset, result in
                        VStack(alignment: .leading, spacing: HXSpace.xs) {
                            if results.count > 1 { name(result) }
                            pips(result, at: offset)
                            change(result)
                        }
                    }
                }
            } else {
                Grid(alignment: .leading, horizontalSpacing: HXSpace.md, verticalSpacing: HXSpace.md) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { offset, result in
                        GridRow {
                            if results.count > 1 { name(result).frame(maxWidth: .infinity, alignment: .leading) }
                            pips(result, at: offset)
                            change(result).frame(maxWidth: results.count > 1 ? nil : .infinity, alignment: .trailing)
                                .gridColumnAlignment(.trailing)
                        }
                    }
                }
            }
        }
        .padding(.top, HXSpace.lg)
        .frame(maxWidth: .infinity, minHeight: WorkoutLayout.rowHeight, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: results.map { LiftResults.spoken($0, frame: .today) }.joined(separator: " ")))
    }

    private func name(_ result: LiftResult) -> some View {
        Text(verbatim: result.name)
            .font(AppFont.subheadline(weight: .semibold))
            .foregroundStyle(Color.hxTextPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func pips(_ result: LiftResult, at offset: Int) -> some View {
        BodyPipRow(states: result.now, delay: Double(offset) * HXMotion.rowStagger)
    }

    /// Drawn empty when there is nothing to compare, so the columns hold.
    @ViewBuilder
    private func change(_ result: LiftResult) -> some View {
        if let change = result.change {
            LiftChangeLabel(change: change).font(AppFont.subheadline(weight: .semibold))
        } else {
            Text(verbatim: "")
        }
    }
}

/// A workout lift by lift, under a "Lifts" header: one neutral card with a row per lift, each a
/// row of pips for this workout over a row for the time before, its weight, and whether it went
/// up or down. The finish screen shows it once the workout is saved (`.today`), and a past
/// workout's page shows it with rows that open the lift's history (`.past`).
struct LiftResultsCard: View {
    let session: BodySession
    var frame: LiftResultsFrame = .today
    /// Each row opens its lift's history.
    var opensLifts = false

    var body: some View {
        let results = LiftResults.results(session)
        if !results.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HXSectionHeader(title: "Lifts", trailing: frame.caption)
                VStack(spacing: 0) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { offset, result in
                        if offset > 0 { PrepRowDivider().padding(.leading, 14) }
                        if opensLifts {
                            NavigationLink(value: ShellPushDestination.bodyLift(result.id)) {
                                LiftResultRow(result: result, frame: frame, showsChevron: true)
                            }
                            .buttonStyle(.chatTactile(.card))
                            .accessibilityHint(Text(verbatim: "Opens this lift's history"))
                        } else {
                            LiftResultRow(result: result, frame: frame, showsChevron: false, order: offset)
                        }
                    }
                }
                .hxCard()
            }
        }
    }
}

/// One lift in `LiftResultsCard`. At accessibility text sizes the weight drops under the pips, so
/// neither is squeezed.
private struct LiftResultRow: View {
    let result: LiftResult
    let frame: LiftResultsFrame
    let showsChevron: Bool
    /// Its place in the card, so the rows' pips land in order.
    var order = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 7) {
                    sets
                    weight(alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                sets.frame(maxWidth: .infinity, alignment: .leading)
                weight(alignment: .trailing)
            }
            if showsChevron { BodyChevron() }
        }
        .padding(.horizontal, HXSpace.cardInset)
        .padding(.vertical, 11)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: LiftResults.spoken(result, frame: frame)))
    }

    /// The name over the two rows of pips. Both rows start in the same column and step by the same
    /// pitch, so set 2 today sits over set 2 last time.
    private var sets: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(verbatim: result.name)
                .font(AppFont.subheadline(weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    label(frame.rowLabel)
                    BodyPipRow(states: result.now, delay: frame == .today ? HXMotion.settle + Double(order) * HXMotion.rowStagger : nil,
                               rise: result.last.isEmpty ? 0 : 16)
                }
                if !result.last.isEmpty {
                    GridRow {
                        label(LiftResultsFrame.lastLabel)
                        BodyPipRow(states: result.last)
                    }
                }
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text)
            .font(AppFont.caption2())
            .foregroundStyle(.hxSecondary)
    }

    /// The weight, and under it how the lift compares: up in the training glow, down or the same
    /// in secondary text.
    private func weight(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            Text(verbatim: result.weightLabel)
                .font(AppFont.subheadline(weight: .semibold))
                .foregroundStyle(Color.hxTextPrimary)
            if let change = result.change {
                LiftChangeLabel(change: change).font(AppFont.caption())
            }
        }
    }
}
