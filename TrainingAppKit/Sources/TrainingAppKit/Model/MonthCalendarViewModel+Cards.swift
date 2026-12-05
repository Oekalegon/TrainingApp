import Foundation
import TrainingCore

/// The intensity and load on the calendar's cards (IOS-101), cached as the iPhone's day list caches them.
extension MonthCalendarViewModel {
    /// The cached values, and the athlete and thresholds they hold for.
    struct CardCaches {
        var athlete: AthleteProfile?
        var intensityParameters: IntensityClassifierParameters?
        var activityIntensities = InputKeyedCache<IntensityAssessment?>()
        var planIntensities = InputKeyedCache<IntensityAssessment?>()
        var loads = InputKeyedCache<TrainingLoad?>()
    }

    /// Drops every cached value when the athlete or the classifier's thresholds change, and those of workouts
    /// and plans no longer loaded.
    func refreshCardCachesIfNeeded() {
        if cardCaches.athlete != model.athlete || cardCaches.intensityParameters != model.intensityParameters {
            cardCaches = CardCaches(athlete: model.athlete, intensityParameters: model.intensityParameters)
        }
        let activityIDs = Set(model.activities.map(\.id))
        cardCaches.activityIntensities.retain(activityIDs)
        cardCaches.loads.retain(activityIDs)
        cardCaches.planIntensities.retain(Set(model.plans.map(\.id)))
    }

    /// A completed workout's intensity, checked against its plan when it has one; `nil` without anything to tell
    /// it from.
    func intensity(of activity: Activity, plan: PlannedActivity?, workout: StructuredWorkout?) -> IntensityAssessment? {
        let inputs = [plan?.id.hashValue ?? 0, workout?.hashValue ?? 0, activity.heartRate.count, activity.duration.hashValue]
        return cardCaches.activityIntensities.value(for: activity.id, inputs: inputs) {
            model.intensity(of: activity)
        }
    }

    /// The intensity a plan's workout is meant to have.
    func intensity(of plan: PlannedActivity, workout: StructuredWorkout?) -> IntensityAssessment? {
        cardCaches.planIntensities.value(for: plan.id, inputs: [workout?.hashValue ?? 0]) {
            model.intensity(of: plan)
        }
    }

    /// A completed workout's training load; `nil` when it can't be scored.
    func load(of activity: Activity, calculator: StatisticsCalculator) -> TrainingLoad? {
        let inputs = [
            activity.sport.hashValue, activity.start.hashValue, activity.duration.hashValue,
            activity.perceivedExertion ?? -1, activity.heartRate.count,
        ]
        return cardCaches.loads.value(for: activity.id, inputs: inputs) {
            let load = calculator.summary(for: activity, athlete: model.athlete).load
            return load.confidence > 0 ? load : nil
        }
    }
}
