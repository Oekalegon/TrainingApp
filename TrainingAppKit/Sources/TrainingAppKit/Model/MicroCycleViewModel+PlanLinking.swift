import Foundation
import TrainingCore

/// Linking a completed activity to the planned workout it fulfilled (MVP2-42). The matching itself
/// is automatic (``TrainingModel``'s import runs ``PlanReconciler``); this is the athlete's way to
/// confirm, correct or undo it.
extension MicroCycleViewModel {
    /// The plan link `activity`'s detail sheet shows, or `nil` when there's nothing to show: the
    /// activity isn't linked and no unmatched plan exists on its day.
    public func planLinkContext(for activity: Activity) -> PlanLinkContext? {
        let linked = activity.linkedPlanID.flatMap { id in model.plans.first { $0.id == id } }
        let candidates = plans(on: activity.start)
            .filter { $0.completedActivityID == nil && $0.id != linked?.id }
            .map(planOption)
        guard linked != nil || !candidates.isEmpty else { return nil }
        let workout = linked.flatMap { plan in model.workouts.first { $0.id == plan.workoutID } }
        let steps = Self.linkedSteps(of: activity, workout: workout)
        return PlanLinkContext(
            linkedPlan: linked.map(planOption),
            linkedPlanSteps: steps.blocks,
            linkedPlanStepsAreRecorded: steps.areRecorded,
            linkedPlanAfter: steps.after,
            isAmbiguous: model.planMatchAmbiguities.contains { $0.activityID == activity.id },
            candidates: candidates,
            suggestion: linked == nil ? suggestedPlan(for: activity).map(planOption) : nil
        )
    }

    /// The unmatched plan of `activity`'s day and sport family whose duration and distance are closest to what was
    /// done, judged as `PlanReconciler` does on what the plan sets; a plan that sets neither comes after one that does.
    private func suggestedPlan(for activity: Activity) -> PlannedActivity? {
        let reconciler = PlanReconciler()
        let scored: [(plan: PlannedActivity, score: Double)] = plans(on: activity.start).compactMap { plan in
            guard plan.completedActivityID == nil,
                  let workout = model.workouts.first(where: { $0.id == plan.workoutID }),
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

    /// The steps of the `workout` that `activity` completed, with the recorded steps laid over them
    /// (MVP2-146) when there are some and they fit, and the stretch after the last step. The iPhone's
    /// sheet and the Mac's inspector both use this.
    static func linkedSteps(
        of activity: Activity, workout: StructuredWorkout?
    ) -> (blocks: [WorkoutBlockCard], areRecorded: Bool, after: WorkoutAfterPlanCard?) {
        guard let workout else { return ([], false, nil) }
        guard let recorded = ActivityStepAligner.align(activity.steps, with: workout) else {
            return (WorkoutBlockCard.cards(for: workout.blocks), false, nil)
        }
        // Each recorded step's position, so a tap on its card can highlight its span on the charts.
        var recordedIDs: [ActivityStep: Int] = [:]
        for (index, step) in activity.orderedSteps.enumerated() where recordedIDs[step] == nil { recordedIDs[step] = index }
        return (
            WorkoutBlockCard.cards(for: workout.blocks, actuals: recorded, recordedIDs: recordedIDs), true,
            ActivityAfterPlan.make(for: activity).map { WorkoutAfterPlanCard.make($0) }
        )
    }

    /// The workout of the plan `activity` completed, if it is linked to one still in the library.
    func linkedWorkout(for activity: Activity) -> StructuredWorkout? {
        activity.linkedPlanID
            .flatMap { id in model.plans.first { $0.id == id } }
            .flatMap { plan in model.workouts.first { $0.id == plan.workoutID } }
    }

    /// Links `activity` to the plan `planID` (replacing its current link), or confirms the current
    /// one when they're the same.
    ///
    /// Then requests a Watch sync (MVP2-116), since the change can link or unlink a plan, and checks
    /// whether the activity is now a field test with a result to confirm.
    ///
    /// - Returns: `true` if the link was made. `false` (nothing changed) if the plan isn't on the
    ///   activity's day or a store failed — the sheet stays open with a message, like a refused join.
    @discardableResult
    public func linkActivity(_ activity: Activity, toPlan planID: UUID, asOf today: Date = .now) async -> Bool {
        do {
            try await model.linkActivity(id: activity.id, toPlan: planID, asOf: today)
        } catch {
            return false
        }
        await refreshPeriodCachesIfNeeded(asOf: today, activitiesChanged: true)
        requestWatchSync(asOf: today)
        // The link decides whether the activity is a field test, and refreshing forgets why an earlier
        // measurement failed, so look again (MVP2-155, MVP2-157).
        await checkForFieldTestResult()
        return true
    }

    /// Removes `activity`'s link to its plan. It isn't matched again automatically afterwards.
    ///
    /// Then requests a Watch sync (MVP2-116), since the change can link or unlink a plan.
    ///
    /// - Returns: `true` if the link was removed.
    @discardableResult
    public func unlinkActivity(_ activity: Activity, asOf today: Date = .now) async -> Bool {
        do {
            try await model.unlinkActivity(id: activity.id, asOf: today)
        } catch {
            return false
        }
        await refreshPeriodCachesIfNeeded(asOf: today, activitiesChanged: true)
        requestWatchSync(asOf: today)
        // The link decides whether the activity is a field test, and refreshing forgets why an earlier
        // measurement failed, so look again (MVP2-155, MVP2-157).
        await checkForFieldTestResult()
        return true
    }

    /// Saves what the athlete entered on an activity's Edit screen (IOS-119): sport and venue (MVP2-151), title, how
    /// hard it felt, notes and tags (IOS-120). The choices survive a re-import. Refreshes the week's caches and the pace history,
    /// which the sport, venue and effort feed.
    ///
    /// - Returns: The activity as saved, or `nil` if it couldn't be saved.
    public func editActivity(_ activity: Activity, with edit: ActivityEdit, asOf today: Date = .now) async -> Activity? {
        let saved: Activity?
        do {
            saved = try await model.editActivity(
                id: activity.id, sport: edit.sport, venue: edit.venue, title: edit.title,
                perceivedExertion: edit.perceivedExertion, notes: edit.notes, tags: edit.chosenTags, asOf: today)
        } catch {
            return nil
        }
        await refreshPeriodCachesIfNeeded(asOf: today, activitiesChanged: true)
        await refreshPaceHistoryIfNeeded(asOf: today, force: true)
        return saved
    }

    /// The athlete's own tags on any activity, in alphabetical order, for the Edit screen to offer (IOS-120).
    /// Empty when the activities couldn't be read: a tag can still be typed.
    public func ownActivityTags() async -> [ActivityTag] {
        let everything = Date.distantPast...Date.distantFuture
        let items = (try? await model.stores.activityStore.activityListItems(in: everything)) ?? []
        return Set(items.flatMap { $0.tags ?? [] }.filter { !$0.isBuiltIn })
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func planOption(_ plan: PlannedActivity) -> PlanLinkContext.PlanOption {
        let summary = plannedCardSummary(for: plan)
        return PlanLinkContext.PlanOption(
            id: plan.id, title: summary.name ?? summary.sport.displayName, extent: summary.extent,
            isExtentEstimated: summary.isExtentEstimated
        )
    }
}
