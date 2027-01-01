import ActivityKit
import AlarmKit
import SwiftUI
import WidgetKit

/// A timer Atlas started, or an alarm he snoozed, counting down on the Lock Screen and in the Dynamic Island.
/// iOS draws the ringing alarm itself.
@available(iOS 26.1, *)
struct AtlasAlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<AtlasAlarmMetadata>.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(AppFont.footnote(weight: .semibold))
                    .foregroundStyle(HermexPaper.plain.glow)
                    .frame(width: 30, height: 30)
                    .background(
                        HermexPaper.plain.wash, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                Text(context.attributes.metadata?.label ?? "Timer")
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineLimit(2)
                Spacer(minLength: 8)
                AtlasAlarmTimeLeft(state: context.state)
                    .font(AppFont.display(style: .title2, weight: .semibold))
                    .foregroundStyle(HermexPaper.plain.glow)
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            // Its own ground: the Lock Screen can draw the content dark while the tint resolves light.
            .background(Color.hxSurface)
            .activityBackgroundTint(Color.hxSurface)
            .activitySystemActionForegroundColor(Color.hxTextPrimary)
        } dynamicIsland: { context in
            let ink = HermexPaper.plain.glow
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.metadata?.label ?? "Timer", systemImage: "timer")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    AtlasAlarmTimeLeft(state: context.state)
                        .font(AppFont.display(style: .title3, weight: .semibold))
                        .foregroundStyle(ink)
                        .padding(.trailing, 8)
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(ink)
            } compactTrailing: {
                AtlasAlarmTimeLeft(state: context.state)
                    .font(AppFont.caption2(weight: .semibold))
                    .foregroundStyle(ink)
                    .frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "timer").foregroundStyle(ink)
            }
            .keylineTint(ink)
        }
    }
}

@available(iOS 26.1, *)
private struct AtlasAlarmTimeLeft: View {
    let state: AlarmPresentationState

    var body: some View {
        if case .countdown(let countdown) = state.mode, countdown.fireDate > Date() {
            Text(timerInterval: Date()...countdown.fireDate, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        } else {
            Text("Time's up")
        }
    }
}
