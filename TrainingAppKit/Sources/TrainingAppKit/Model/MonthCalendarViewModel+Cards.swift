import Foundation
import TrainingCore

/// The intensity, load and planned figures on the calendar's cards (IOS-101), cached as the iPhone's workouts list
/// caches them: the grid is read on every redraw.
extension MonthCalendarViewModel {
    /// The cached values, and the athlete and thresholds they hold for.
    struct CardCaches {
        var athlete: AthleteProfile?
        var intensityParameters: IntensityClassifierParameters?
        var activityIntensities = InputKeyedCache<IntensityAssessment?>()
        var planIntensities = InputKeyedCache<IntensityAssessment?>()
        var loads = InputKeyedCache<TrainingLoad?>()
        var summaries = InputKeyedCache<MicroCycleViewModel.PlannedCardSummary>()
        var expectations = InputKeyedCache<Expectation>()
    }

    /// Drops every cached value when the athlete or the classifier's thresholds change, and those of workouts
    /// and plans no longer loaded.
    func refreshCardCachesIfNeeded() {
        if cardCaches.athlete != model.athlete || cardCaches.intensityParameters != model.intensityParameters {
            cardCaches = CardCaches(athlete: model.athlete, intensityParameters: model.intensityParameters)
        }
        let activityIDs = Set(model.activities.map(\.id))
        let planIDs = Set(model.plans.map(\.id))
        cardCaches.activityIntensities.retain(activityIDs)
        cardCaches.loads.retain(activityIDs)
        cardCaches.planIntensities.retain(planIDs)
        cardCaches.summaries.retain(planIDs)
        cardCaches.expectations.retain(planIDs)
    }

    /// Estimates the cards' planned loads with `estimator` from now on.
    func useForCards(_ estimator: any PlannedLoadEstimator) {
        let references = (estimator as? LinkedActivityRefinedEstimator)?.references
        guard references != (cardEstimator as? LinkedActivityRefinedEstimator)?.references else { return }
        cardEstimatorGeneration += 1
        cardEstimator = estimator
    }

    /// A completed workout's intensity, checked against its plan when it has one; `nil` without anything to tell
    /// it from.
    func intensity(of activity: Activity) -> IntensityAssessment? {
        // The link the classifier follows: the activity's own.
        let plan = activity.linkedPlanID.flatMap { id in model.plans.first { $0.id == id } }
        let workout = plan.flatMap { plan in model.workouts.first { $0.id == plan.workoutID } }
        let inputs = [
            activity.linkedPlanID?.hashValue ?? 0, workout?.hashValue ?? 0, activity.heartRate.count,
            activity.duration.hashValue, activity.start.hashValue, activity.perceivedExertion ?? -1,
        ]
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

    /// What a plan's card shows, with the same expected load as the inspector.
    func cardSummary(of plan: PlannedActivity, workout: StructuredWorkout?) -> MicroCycleViewModel.PlannedCardSummary {
        // Read outside the cache, so that a view reading the grid redraws when the estimator is replaced.
        let estimator = cardEstimator
        return cardCaches.summaries.value(for: plan.id, inputs: summaryInputs(of: plan, workout: workout)) {
            MicroCycleViewModel.PlannedCardSummary.make(
                plan: plan, workout: workout, athlete: model.athlete,
                calculator: StatisticsCalculator(estimator: estimator)
            )
        }
    }

    /// What `plan` expected of `activity`, which completed it. The load is estimated as it was before that
    /// activity, as on the iPhone: its own load is among the refinement's references, and a plan's expectation
    /// mustn't be informed by how it was actually done.
    func expectation(of plan: PlannedActivity, workout: StructuredWorkout, before activity: Activity) -> Expectation {
        let estimator = cardEstimator
        let inputs = summaryInputs(of: plan, workout: workout) + [activity.id.hashValue, activity.start.hashValue]
        return cardCaches.expectations.value(for: plan.id, inputs: inputs) {
            let before = (estimator as? LinkedActivityRefinedEstimator)?
                .excludingReferences(onOrAfter: activity.start) ?? estimator
            let summary = MicroCycleViewModel.PlannedCardSummary.make(
                plan: plan, workout: workout, athlete: model.athlete,
                calculator: StatisticsCalculator(estimator: before)
            )
            return Expectation(
                duration: summary.duration, distanceMeters: summary.distanceMeters, load: summary.load,
                isDurationEstimated: summary.isDurationEstimated, isDistanceEstimated: summary.isDistanceEstimated,
                isLoadEstimated: summary.isLoadEstimated
            )
        }
    }

    private func summaryInputs(of plan: PlannedActivity, workout: StructuredWorkout?) -> [Int] {
        [
            plan.expectedLoadOverride?.hashValue ?? 0, plan.isExpectedLoadEstimated ? 1 : 0, plan.date.hashValue,
            workout?.hashValue ?? 0, cardEstimatorGeneration,
        ]
    }
}
