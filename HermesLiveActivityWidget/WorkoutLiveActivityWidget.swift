import ActivityKit
import SwiftUI
import WidgetKit

/// The live workout (`WorkoutActivityAttributes`): the next set in Body's glow on `hxSurface`, with a pip a set.
/// No timer runs here. A tap opens the app, where the workout is still on screen.
struct WorkoutLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            WorkoutLockScreenView(context: context)
                .activityBackgroundTint(Color.hxSurface)
                .activitySystemActionForegroundColor(Color.hxTextPrimary)
        } dynamicIsland: { context in
            let ink = HermexPaper.video.glow
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(verbatim: context.state.lift)
                        .font(AppFont.subheadline(weight: .semibold))
                        .foregroundStyle(ink)
                        .lineLimit(2)
                        .padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(verbatim: context.state.load)
                        .font(AppFont.display(style: .title3, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(verbatim: context.state.detail).font(AppFont.footnote())
                        Spacer(minLength: 8)
                        WorkoutPips(state: context.state, empty: HermexPaper.video.edge)
                    }
                    .padding(.horizontal, 8)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").foregroundStyle(ink)
            } compactTrailing: {
                Text(verbatim: context.state.load)
                    .font(AppFont.caption2(weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: 64)
            } minimal: {
                Image(systemName: "dumbbell.fill").foregroundStyle(ink)
            }
            .keylineTint(ink)
        }
    }
}

private struct WorkoutLockScreenView: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        let state = context.state
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: state.lift)
                    .font(AppFont.display(style: .title3, weight: .semibold))
                    .foregroundStyle(HermexPaper.video.glow)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text(verbatim: state.load)
                    .font(AppFont.display(style: .title2, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
                    .contentTransition(.numericText())
            }
            HStack {
                Text(verbatim: state.detail)
                    .font(AppFont.subheadline())
                    .foregroundStyle(Color.hxTextSecondary)
                Spacer(minLength: 8)
                WorkoutPips(state: state, empty: Color.hxSeparator)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        // Its own ground: the Lock Screen can draw the content dark while the tint resolves light.
        .background(Color.hxSurface)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(context.attributes.day). Next: \(state.lift), \(state.detail), \(state.load)"))
    }
}

/// A pip a set, filled as he does them: the app's `BodySetPip`, which this target doesn't have.
private struct WorkoutPips: View {
    let state: WorkoutActivityAttributes.ContentState
    /// A set still to do: a separator ring on the neutral Lock Screen, the paper's edge on the black island.
    let empty: Color

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<max(state.total, 0), id: \.self) { index in
                Circle()
                    .strokeBorder(index < state.done ? HermexPaper.video.glow : empty, lineWidth: 1.5)
                    .background(Circle().fill(index < state.done ? HermexPaper.video.glow : Color.clear))
                    .frame(width: 10, height: 10)
            }
        }
        .accessibilityHidden(true)
    }
}
