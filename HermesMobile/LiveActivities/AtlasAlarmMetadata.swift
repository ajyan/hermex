import AlarmKit

/// What an alarm or timer Atlas set carries to its Lock Screen countdown. Shared by the app, which schedules
/// it, and the widget extension, which draws the countdown.
@available(iOS 26.1, *)
struct AtlasAlarmMetadata: AlarmMetadata {
    let label: String
}
