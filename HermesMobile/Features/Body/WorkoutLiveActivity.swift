@preconcurrency import ActivityKit
import Foundation

/// Keeps the workout's Lock Screen view (`WorkoutActivityAttributes`) on the next set. The workout screen holds
/// one, so leaving the workout ends it. Updates go out one after another, so an old set never lands on a newer one.
@MainActor
final class WorkoutLiveActivity {
    /// Past this without a tick the Lock Screen dims it, in case the app was closed mid-workout.
    private static let staleAfter: TimeInterval = 45 * 60

    private var activity: Activity<WorkoutActivityAttributes>?
    private var shown: WorkoutActivityAttributes.ContentState?
    private var tail: Task<Void, Never>?

    /// Shows `next`, or takes the view away when there is no set left to do.
    func show(_ next: WorkoutActivityAttributes.ContentState?, day: String) {
        guard next != shown else { return }
        shown = next
        guard let next else {
            guard let activity else { return }
            self.activity = nil
            enqueue { await activity.end(nil, dismissalPolicy: .immediate) }
            return
        }
        let content = ActivityContent(state: next, staleDate: Date().addingTimeInterval(Self.staleAfter))
        if let activity {
            enqueue { await activity.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            let leftover = Activity<WorkoutActivityAttributes>.activities
            enqueue { for old in leftover { await old.end(nil, dismissalPolicy: .immediate) } }
            activity = try? Activity.request(attributes: WorkoutActivityAttributes(day: day), content: content)
        }
    }

    /// Ends any workout view the last run of the app left behind.
    static func endLeftovers() async {
        for old in Activity<WorkoutActivityAttributes>.activities { await old.end(nil, dismissalPolicy: .immediate) }
    }

    private func enqueue(_ work: @escaping () async -> Void) {
        let before = tail
        tail = Task {
            await before?.value
            await work()
        }
    }

    deinit {
        guard let activity else { return }
        let before = tail
        Task {
            await before?.value
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}

extension WorkoutViewModel {
    /// The set to do next, for the Lock Screen: nil before the first tick, and once everything is done or the
    /// workout is finished.
    var nextUp: WorkoutActivityAttributes.ContentState? {
        guard let session, saveStatus != .finished,
              session.exercises.contains(where: { $0.sets.contains(where: \.done) }) else { return nil }
        return Self.nextUp(from: current, in: session.exercises)
    }

    static func nextUp(from current: Int, in exercises: [BodyExercise]) -> WorkoutActivityAttributes.ContentState? {
        guard exercises.indices.contains(current) else { return nil }
        // A finished lift still on screen has nothing left: the next one is what he walks to.
        let e = isComplete(exercises[current]) ? following(current, in: exercises) : current
        let group = group(of: e, in: exercises)
        if exercises[e].section == .warmup {
            guard let move = group.first(where: { !isComplete(exercises[$0]) }) else { return nil }
            return .init(lift: exercises[move].name, detail: "Warm-up", load: WorkoutWarmup.dose(exercises[move]),
                         done: group.filter { isComplete(exercises[$0]) }.count, total: group.count)
        }
        guard let next = nextSet(pairedRows(exercises, group: group), in: exercises),
              let at = group.first(where: { i in exercises[i].sets.contains { $0.uid == next } }),
              let s = exercises[at].sets.firstIndex(where: { $0.uid == next }) else { return nil }
        let lift = exercises[at], set = lift.sets[s]
        let measure = BodyMeasure(lift)
        let weight = WorkoutCopy.shortWeight(unit: lift.unit, weight: set.weight)
        let count = measure.count(set).map { WorkoutCopy.count($0, measure) }
        let detail = set.kind == .warm ? "Warm-up set" : "Set \(WorkoutCopy.tag(lift, set: s)) of \(lift.workSets.count)"
        return .init(lift: lift.name, detail: detail,
                     load: [weight, count].compactMap { $0 }.joined(separator: measure == .reps ? " × " : " · "),
                     done: lift.workSets.filter(\.done).count, total: lift.workSets.count)
    }
}
