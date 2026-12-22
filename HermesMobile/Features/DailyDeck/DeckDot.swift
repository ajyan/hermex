import SwiftUI

// Shared with the Goals widget (HermesLiveActivityWidget), so it needs only SwiftUI.

/// The dot grid every front row shares, so day dots and pips line up in the same columns: one fixed
/// column per day (or pip), the dot centered in it, and every row starting at the same leading edge.
enum DeckDots {
    static let column: CGFloat = 26
    static let dot: CGFloat = 16
    static let weekdays = ["M", "T", "W", "T", "F", "S", "S"]
}

/// One dot. `ink` is the card's ink; a done day is filled, today ringed, yesterday waiting on its check-in
/// ringed with a plus, a habit kept only at its minimum half filled, a missed day a faint ring, a skipped day a
/// faint fill, a day ahead dashed, a day it isn't due a small mark.
struct DeckDot: View {
    let state: String
    let ink: Color
    /// The fixed column the dot sits centered in.
    var column: CGFloat = DeckDots.column
    /// The dot's diameter; large text grows it (`GoalDotMetrics`).
    var size: CGFloat = DeckDots.dot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let plus = size * 7 / 16
        ZStack {
            switch state {
            case "done":
                // Lands when a check-in fills it inside an animated transaction (`HXMotion.pop` on the tappable
                // mark); static grids and the widget draw it without one, so nothing moves there. A fade under
                // Reduce Motion, for a transaction that still animates then (`panel`'s crossfade).
                Circle().fill(ink)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            case "min":
                // The habit card's minimum: kept, but only the small version, so half the dot is filled.
                Circle().strokeBorder(ink, lineWidth: 1.75)
                Circle().fill(ink).mask(HStack(spacing: 0) { Rectangle(); Color.clear })
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            case "skip":
                Circle().fill(ink.opacity(0.35))
            case "today":
                Circle().strokeBorder(ink, lineWidth: 1.75)
            case "ask":
                Circle().strokeBorder(ink, lineWidth: 1.75)
                Capsule().fill(ink).frame(width: plus, height: 1.75)
                Capsule().fill(ink).frame(width: 1.75, height: plus)
            case "ahead":
                Circle().strokeBorder(ink.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            case "off":
                Circle().fill(ink.opacity(0.2)).frame(width: size / 4, height: size / 4)
            default:  // missed; half ink keeps the empty ring near 3:1 on a dark card
                Circle().strokeBorder(ink.opacity(0.55), lineWidth: 1) // design-drift: allow an empty ring is a mark, not text
            }
        }
        .frame(width: size, height: size)
        .frame(width: column)
    }
}
