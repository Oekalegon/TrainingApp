import Foundation
import TrainingCore

/// The intensity profile (IOS-106) behind the workouts list's run cards. Cached like the cards' intensities: a done run's
/// walks its heart-rate samples, and the cards are read on every frame of the period swipe.
extension MicroCycleViewModel {
    /// A completed activity's profile, from its heart rate; `nil` when it has none to draw
    /// (``IntensityProfile/performed(_:athlete:gapThresholdSeconds:)``).
    func intensityProfile(for activity: Activity) -> IntensityProfile? {
        refreshCardCachesIfNeeded()
        let inputs = [
            activity.sport.hashValue, activity.start.hashValue, activity.duration.hashValue, activity.heartRate.count,
        ]
        return activityProfileCache.value(for: activity.id, inputs: inputs) {
            IntensityProfile.performed(
                activity, athlete: model.athlete, gapThresholdSeconds: statisticsCalculator.gapThresholdSeconds
            )
        }
    }

    /// A plan's profile, from its workout's steps; `nil` when the workout isn't loaded or isn't a run.
    func intensityProfile(for plan: PlannedActivity) -> IntensityProfile? {
        refreshCardCachesIfNeeded()
        let workout = workout(for: plan)
        return planProfileCache.value(for: plan.id, inputs: cardInputs(for: plan, workout: workout)) {
            workout.flatMap { IntensityProfile.planned($0, athlete: model.athlete) }
        }
    }
}
