import ActivityKit
import Foundation

/// The live workout on the Lock Screen and Dynamic Island: the set to do next. Started by the workout screen at
/// the first tick and ended when the workout is finished or left. It never shows a rest timer. Shared by the app,
/// which starts it, and the widget, which draws it.
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// "Incline bench", or the warm-up move.
        var lift: String
        /// "Set 2 of 4", "Warm-up set", or "Warm-up".
        var detail: String
        /// "115 × 8", "BW × 12", "60 s": what the set asks for.
        var load: String
        /// The card's sets, or the warm-up's moves, done so far.
        var done: Int
        var total: Int
    }

    /// "Push".
    let day: String
}
