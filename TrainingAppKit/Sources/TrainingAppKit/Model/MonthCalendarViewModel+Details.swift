import Foundation
import TrainingCore

extension MonthCalendarViewModel {
    /// Everything the inspector shows about a calendar entry.
    struct EntryDetails {
        /// A completed workout: its figures, charts and, when it was planned, the plan's steps.
        struct Completed {
            let activity: ActivityDetailViewModel
            /// The name of the workout it was planned from; `nil` without a plan.
            let plannedName: String?
            let steps: [WorkoutBlockCard]
            /// Whether ``steps`` carry what was done in each.
            let stepsAreRecorded: Bool
            let after: WorkoutAfterPlanCard?
        }

        /// A plan without its completed workout here: still to do, missed, or done and not uploaded.
        struct Planned {
            /// The expected load, `nil` when the plan's workout is gone and it has no load of its own.
            let load: Double?
            let isLoadEstimated: Bool
            /// Empty when the plan's workout is no longer in the library.
            let steps: [WorkoutBlockCard]
            let isWorkoutMissing: Bool
        }

        enum Content {
            case completed(Completed)
            case planned(Planned)
        }

        /// When it was done, or the day it is planned for.
        let date: Date
        let content: Content
    }

    /// Reads what the inspector shows about `entry`.
    ///
    /// - Returns: `nil` when the workout or plan is no longer there, or the stores can't be read.
    func details(of entry: Entry) async -> EntryDetails? {
        let plan: PlannedActivity?
        if let planID = entry.planID {
            plan = try? await model.stores.planStore.plan(id: planID)
        } else {
            plan = nil
        }
        let workout = plan.flatMap { plan in model.workouts.first { $0.id == plan.workoutID } }

        if entry.status == .completed {
            guard let activity = model.activities.first(where: { $0.id == entry.id }) else { return nil }
            let steps = MicroCycleViewModel.linkedSteps(of: activity, workout: workout)
            return EntryDetails(date: activity.start, content: .completed(EntryDetails.Completed(
                activity: ActivityDetailViewModel(
                    activity: activity, athlete: model.athlete, planWorkout: workout, title: entry.title
                ),
                plannedName: workout?.name, steps: steps.blocks, stepsAreRecorded: steps.areRecorded, after: steps.after
            )))
        }

        guard let plan else { return nil }
        let summary = MicroCycleViewModel.PlannedCardSummary.make(
            plan: plan, workout: workout, athlete: model.athlete,
            calculator: StatisticsCalculator(estimator: await model.refinedEstimator())
        )
        return EntryDetails(date: plan.date, content: .planned(EntryDetails.Planned(
            load: summary.load, isLoadEstimated: summary.isLoadEstimated,
            steps: workout.map { WorkoutBlockCard.cards(for: $0.blocks) } ?? [], isWorkoutMissing: workout == nil
        )))
    }
}
