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
            /// Another activity it overlaps, unless the athlete dismissed the warning on the iPhone (APP-78).
            let overlap: OverlapContext?
            /// The pieces it was joined from, earliest first; empty for an ordinary one.
            let parts: [JoinedPart]
            /// The name of a plan of the day it may have been, when it is linked to none.
            let suggestedPlanName: String?
        }

        /// A plan without its completed workout here: still to do, missed, or done and not uploaded.
        struct Planned {
            /// The iPhone's Planned Workout view model (IOS-166), for the info panel's tabs (MAC-112). Nothing here
            /// touches the Watch, so it has no scheduler.
            let detail: PlannedWorkoutDetailViewModel
            @MainActor var isWorkoutMissing: Bool { detail.workout == nil }
        }

        enum Content {
            case completed(Completed)
            case planned(Planned)
        }

        /// When it was done, or the day it is planned for.
        let date: Date
        let content: Content
    }

    /// What a done activity is called: the athlete's own name, else its plan's workout, else its sport.
    static func title(of activity: Activity, workout: StructuredWorkout?) -> String {
        activity.title ?? workout?.name ?? activity.sport.displayName
    }

    /// What another activity is called on the overlap card: as its calendar entry is.
    private func title(of activity: Activity) -> String {
        let plan = activity.linkedPlanID.flatMap { id in model.plans.first { $0.id == id } }
        return Self.title(of: activity, workout: plan.flatMap { plan in model.workouts.first { $0.id == plan.workoutID } })
    }

    /// The name of the plan of the activity's day it may have been (``PlanSuggestion``), if any.
    private func suggestedPlanName(for activity: Activity) -> String? {
        let day = model.plans.filter { calendar.isDate($0.date, inSameDayAs: activity.start) }
        guard let plan = PlanSuggestion.best(for: activity, among: day, workouts: model.workouts) else { return nil }
        return model.workouts.first { $0.id == plan.workoutID }?.name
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
            // The plan's steps against what was done, for the Steps tab (MAC-112); the Mac doesn't change the link.
            let planLink = plan.map { plan in
                PlanLinkContext(
                    linkedPlan: PlanLinkContext.PlanOption(
                        id: plan.id, title: workout?.name ?? entry.title, extent: nil, isExtentEstimated: false),
                    linkedPlanNotes: plan.notes,
                    linkedPlanSteps: steps.blocks, linkedPlanStepsAreRecorded: steps.areRecorded,
                    linkedPlanAfter: steps.after, isAmbiguous: false, candidates: [])
            }
            return EntryDetails(date: activity.start, content: .completed(EntryDetails.Completed(
                activity: ActivityDetailViewModel(
                    activity: activity, athlete: model.athlete, planLinkContext: planLink, planWorkout: workout,
                    title: entry.title, intensity: intensity(of: activity), tags: model.tags(for: activity),
                    shoes: model.shoes
                ),
                plannedName: workout?.name, steps: steps.blocks, stepsAreRecorded: steps.areRecorded, after: steps.after,
                overlap: OverlapContext.best(
                    for: activity, advice: model.overlapAdvice, activities: model.activities, title: title(of:)),
                parts: await joinedParts(activity.id),
                suggestedPlanName: activity.linkedPlanID == nil ? suggestedPlanName(for: activity) : nil
            )))
        }

        guard let plan else { return nil }
        let detail = PlannedWorkoutDetailViewModel(
            model: model, plan: plan, statisticsCalculator: StatisticsCalculator(estimator: await model.refinedEstimator()),
            scheduler: nil)
        return EntryDetails(date: plan.date, content: .planned(EntryDetails.Planned(detail: detail)))
    }
}
