import Foundation
import SwiftUI
import TrainingCore

/// What a done activity's screen says beyond its own figures, worked out the same way for the iPhone's screen and the
/// Mac's info panel (APP-78).
extension OverlapContext {
    /// The overlap of `activity` worth showing: the highest-priority pairing, so a real issue (or a join) is never hidden
    /// behind a ``OverlapRecommendation/possibleMultisport`` one that merely sorted earlier.
    static func best(
        for activity: Activity, advice: [ActivityOverlapAdvice], activities: [Activity], title: (Activity) -> String
    ) -> OverlapContext? {
        var best: OverlapContext?
        for advice in advice where advice.first == activity.id || advice.second == activity.id {
            let otherID = advice.first == activity.id ? advice.second : advice.first
            guard let other = activities.first(where: { $0.id == otherID }) else { continue }
            if let best, best.recommendation.priority <= advice.recommendation.priority { continue }
            best = OverlapContext(recommendation: advice.recommendation, otherActivity: other, otherActivityTitle: title(other))
        }
        return best
    }

    /// What is wrong, naming the other activity by its title and start time.
    func message(timeZone: TimeZone) -> Text {
        var format = Date.FormatStyle.dateTime.hour().minute()
        format.timeZone = timeZone
        let other = Text("\(otherActivityTitle) at \(Text(otherActivity.start, format: format))")
        return switch recommendation {
        case .duplicate: Text("This looks like a duplicate of \(other).")
        case .merge: Text("This overlaps \(other), but the data differs. Pick which one to keep.")
        case .conflict: Text("This overlaps \(other). They likely describe the same session; pick which one happened.")
        case .join: Text("This and \(other) look like one session that was recorded in two parts.")
        case .possibleMultisport:
            Text("This is close to \(other), likely a separate leg of the same multisport session. No action needed.")
        }
    }
}

/// The plan a done activity without one may have been (IOS-121).
enum PlanSuggestion {
    /// The unmatched plan among `plans` (those of the activity's day) of its sport family whose duration and distance are
    /// closest to what was done, judged as `PlanReconciler` does on what the plan sets; a plan that sets neither comes
    /// after one that does.
    static func best(for activity: Activity, among plans: [PlannedActivity], workouts: [StructuredWorkout]) -> PlannedActivity? {
        let reconciler = PlanReconciler()
        let scored: [(plan: PlannedActivity, score: Double)] = plans.compactMap { plan in
            guard plan.completedActivityID == nil,
                  let workout = workouts.first(where: { $0.id == plan.workoutID }),
                  workout.sport.isSameFamily(as: activity.sport, venue: workout.venue, otherVenue: activity.venue)
            else { return nil }
            var errors: [Double] = []
            if let seconds = reconciler.plannedDuration(of: workout) { errors.append(abs(activity.duration - seconds) / seconds) }
            if let meters = reconciler.plannedDistance(of: workout), let done = activity.distanceMeters {
                errors.append(abs(done - meters) / meters)
            }
            return (plan, errors.isEmpty ? .infinity : errors.reduce(0, +) / Double(errors.count))
        }
        return scored.min { $0.score < $1.score }?.plan
    }
}
