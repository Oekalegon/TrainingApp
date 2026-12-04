import Foundation
import TrainingCore

/// The changes made on the Mac calendar (MAC-104, MAC-105 for races and goals): run one after another, and each registered
/// with the window's `UndoManager`, since nothing in the inspector waits to be saved.
extension MonthCalendarViewModel {
    /// A stored plan and its workout.
    struct PlanSnapshot: Equatable, Sendable {
        let plan: PlannedActivity
        /// `nil` when the plan's workout is no longer in the library.
        let workout: StructuredWorkout?
    }

    /// One change to one plan: what was there before it and after it.
    struct PlanChange: Sendable {
        /// What the Edit menu calls it: "Move Workout".
        let name: String
        let planID: UUID
        /// `nil` when the change added the plan.
        let before: PlanSnapshot?
        /// `nil` when the change removed the plan.
        let after: PlanSnapshot?
        /// Whether the change made the plan's workout along with the plan, so that undoing it removes both.
        var madeWorkout = false

        var reversed: PlanChange {
            PlanChange(name: name, planID: planID, before: after, after: before, madeWorkout: madeWorkout)
        }
    }

    /// Runs `work` once every change asked for before it has ended.
    @discardableResult
    func enqueue<Value: Sendable>(_ work: @escaping @MainActor () async -> Value) -> Task<Value, Never> {
        let previous = lastChange
        let task = Task {
            await previous?.value
            return await work()
        }
        lastChange = Task { _ = await task.value }
        return task
    }

    /// Runs one change to the plans, in its turn. `body` returns `nil` when the stored plan no longer
    /// allows it, and the month is then reloaded.
    ///
    /// - Parameter done: What failed, in the message: "moved".
    /// - Returns: Whether the change was made.
    func change(
        _ done: String, asOf today: Date, _ body: @escaping @MainActor () async throws -> PlanChange?
    ) async -> Bool {
        await enqueue { [self] in await perform(done, asOf: today, body) }.value
    }

    /// ``change(_:asOf:_:)`` for work that has its turn already.
    func perform(
        _ done: String, asOf today: Date, _ body: @MainActor () async throws -> PlanChange?
    ) async -> Bool {
        do {
            guard let change = try await body() else {
                await load(asOf: today)
                return false
            }
            errorMessage = nil
            register(change)
            await refreshGraph(asOf: today)
            return true
        } catch {
            errorMessage = "The workout couldn't be \(done): \(error.localizedDescription)"
            return false
        }
    }

    /// The stored plan with `planID` and its workout; `nil` when there is no such plan.
    func snapshot(planID: UUID) async throws -> PlanSnapshot? {
        guard let plan = try await model.stores.planStore.plan(id: planID) else { return nil }
        let workout = try await model.stores.workoutStore.workouts().first { $0.id == plan.workoutID }
        return PlanSnapshot(plan: plan, workout: workout)
    }

    private func register(_ change: PlanChange) {
        register(name: change.name) { $0.replay(change.reversed) }
    }

    /// Registers a change to be undone: `undo` takes it back, and registers its own opposite.
    func register(name: String, undo: @escaping @MainActor @Sendable (MonthCalendarViewModel) -> Void) {
        guard let undoManager else { return }
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated { undo(target) }
        }
        undoManager.setActionName(name)
        undoManager.endUndoGrouping()
    }

    /// Undoes or redoes: makes `change`, in its turn.
    private func replay(_ change: PlanChange) {
        // Now, while the manager is still undoing, so that this lands on its redo stack (or the other way).
        register(change)
        enqueue { [self] in await apply(change, asOf: now()) }
    }

    /// Takes the plan from ``PlanChange/before`` to ``PlanChange/after``, unless it is no longer as before:
    /// a change made since, here or on another device, is never overwritten.
    private func apply(_ change: PlanChange, asOf today: Date) async {
        do {
            guard Self.isSame(try await snapshot(planID: change.planID)?.plan, change.before?.plan) else {
                await load(asOf: today)
                errorMessage = "\(change.name) couldn't be undone or redone: the workout has changed since."
                return
            }
            if let target = change.after {
                if let workout = target.workout,
                   try await !model.stores.workoutStore.workouts().contains(where: { $0.id == workout.id }) {
                    try await model.add(workout, asOf: today)
                }
                try await model.add(target.plan, asOf: today)
                select(planID: change.planID)
            } else {
                try await model.deletePlan(id: change.planID, asOf: today)
                if selectedEntryID == change.planID { deselect() }
            }
            // A workout made for this plan alone goes with it; a deleted plan's stays in the library.
            if let old = change.before?.workout, old.id != change.after?.workout?.id,
               change.after != nil || change.madeWorkout {
                try await model.deleteWorkoutIfUnreferenced(id: old.id, asOf: today)
            }
            errorMessage = nil
            if let date = change.after?.plan.date, !gridRange().contains(date) {
                await showMonth(containing: date, asOf: today)
            } else {
                await refreshGraph(asOf: today)
            }
        } catch {
            errorMessage = "\(change.name) couldn't be undone or redone: \(error.localizedDescription)"
        }
    }

    /// Whether two stored plans are the same in everything a change here touches or must not overwrite.
    private static func isSame(_ one: PlannedActivity?, _ other: PlannedActivity?) -> Bool {
        guard let one, let other else { return one == nil && other == nil }
        return one.date == other.date && one.workoutID == other.workoutID
            && one.expectedLoadOverride == other.expectedLoadOverride
            && one.completedActivityID == other.completedActivityID
    }
}
