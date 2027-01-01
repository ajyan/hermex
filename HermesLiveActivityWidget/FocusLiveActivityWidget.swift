import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// A habit's focus timer (`FocusActivityAttributes`): on the Lock Screen, the habit in its glow on `hxSurface`, the
/// time left, his plan in the serif, and End early and Add 15 min; in the Dynamic Island, the time left. Once the
/// time is up it says so and keeps only End.
struct FocusLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            FocusLockScreenView(context: context)
                .activityBackgroundTint(Color.hxSurface)
                .activitySystemActionForegroundColor(Color.hxTextPrimary)
        } dynamicIsland: { context in
            let ink = FocusStyle.paper(context.attributes).glow
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.title, systemImage: "timer")
                        .font(AppFont.footnote(weight: .semibold))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                        .padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FocusTimeLeft(context: context)
                        .font(AppFont.display(style: .title3, weight: .semibold))
                        .foregroundStyle(ink)
                        .padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let plan = context.attributes.plan {
                        Text(plan)
                            .font(AppFont.serif(style: .footnote))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(ink)
            } compactTrailing: {
                FocusTimeLeft(context: context)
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

/// The habit's paper on the timer, as the card resolves it (`DeckHabit.habitPaper`): never `opener`, `plain`
/// for a name it doesn't know, so the timer wears the same hue as the habit's dots.
enum FocusStyle {
    static func paper(_ attributes: FocusActivityAttributes) -> HermexPaper {
        switch attributes.paper {
        case "quote": .quote
        case "book": .book
        case "wiki": .wiki
        case "reading": .reading
        case "notes": .notes
        case "video": .video
        case "past": .past
        case "advisor": .advisor
        case "mandarin": .mandarin
        case "ledger": .ledger
        case "dusk": .dusk
        case "kitchen": .kitchen
        case "orchid": .orchid
        default: .plain
        }
    }
}

/// The time left counting down, or "Time's up" once the timer has passed its end.
private struct FocusTimeLeft: View {
    let context: ActivityViewContext<FocusActivityAttributes>

    var body: some View {
        let endsAt = context.state.endsAt
        if context.isStale || endsAt <= Date() {
            Text("Time's up")
        } else {
            Text(timerInterval: Date()...endsAt, countsDown: true)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        }
    }
}

private struct FocusLockScreenView: View {
    let context: ActivityViewContext<FocusActivityAttributes>

    var body: some View {
        let paper = FocusStyle.paper(context.attributes)
        let done = context.isStale || context.state.endsAt <= Date()
        // iOS cuts a Lock Screen view off at 160 pt: this spacing, the 14 pt padding and the plan in callout make room
        // for the plan's second line.
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "timer")
                    .font(AppFont.footnote(weight: .semibold))
                    .foregroundStyle(paper.glow)
                    .frame(width: 30, height: 30)
                    .background(paper.wash, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                Text(context.attributes.title)
                    .font(AppFont.subheadline(weight: .semibold))
                    .foregroundStyle(paper.glow)
                    .lineLimit(1)
                Spacer(minLength: 8)
                FocusTimeLeft(context: context)
                    .font(AppFont.display(style: .title2, weight: .semibold))
                    .foregroundStyle(paper.glow)
            }
            if let plan = context.attributes.plan {
                Text(plan)
                    .font(AppFont.serif(style: .callout))
                    .foregroundStyle(Color.hxTextPrimary)
                    .lineLimit(2)
            }
            HStack(spacing: 8) {
                FocusButton(title: done ? "End" : "End early", paper: paper, intent: EndFocusIntent())
                if !done {
                    FocusButton(title: "Add 15 min", paper: paper, intent: AddFocusMinutesIntent())
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        // Its own ground: the Lock Screen can draw the content dark while the tint resolves light.
        .background(Color.hxSurface)
    }
}

/// A secondary button on the habit's wash and edge, in its glow, like the app's `.hxSecondary` on a paper.
private struct FocusButton<Intent: AppIntent>: View {
    let title: String
    let paper: HermexPaper
    let intent: Intent

    var body: some View {
        Button(intent: intent) {
            Text(title)
                .font(AppFont.callout(weight: .semibold))
                .foregroundStyle(paper.glow)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(paper.wash, in: Capsule())
                .overlay(Capsule().strokeBorder(paper.edge, lineWidth: 0.5))
        }
        .buttonStyle(.plain)  // design-drift: allow the widget has no HXButtonStyle; this draws .hxSecondary's capsule
    }
}
