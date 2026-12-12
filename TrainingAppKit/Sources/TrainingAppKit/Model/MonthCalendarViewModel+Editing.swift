import Foundation
import TrainingCore

/// Changing and deleting a planned workout from the Mac calendar (MAC-104). The inspector saves each
/// change as it is made; undo takes it back.
///
/// Nothing here touches the Watch: the iPhone puts the coming days on it when its app is next opened.
extension MonthCalendarViewModel {
    /// The editor of one plan, and the plan as stored when the editor last agreed with it.
    @MainActor
    final class PlanEdit {
        var base: PlanSnapshot
        /// The same editor as the iPhone's sheet.
        let editor: PlannedWorkoutSheetViewModel
        var planID: UUID { base.plan.id }

        init(base: PlanSnapshot, editor: PlannedWorkoutSheetViewModel) {
            self.base = base
            self.editor = editor
        }
    }

    private struct SaveRefused: Error {}

    /// Only a plan still to do, or missed, can be changed or deleted: a done one is history.
    public func canEdit(_ entry: Entry) -> Bool {
        entry.planID != nil && entry.isMovable
    }

    /// The editor of `entry`, once ``openEditor(for:)`` has made it.
    func edit(for entry: Entry) -> PlanEdit? {
        guard canEdit(entry), let planEdit, planEdit.planID == entry.planID else { return nil }
        return planEdit
    }

    /// Makes the editor of `entry`'s plan, or replaces it when the plan was changed elsewhere (on the
    /// iPhone, by moving it, by an undo). An editor that agrees with the stored plan is kept.
    func openEditor(for entry: Entry) async {
        guard canEdit(entry), let planID = entry.planID else { return }
        // In its turn: never in the middle of a save, and in the order asked for, so that the editor is the
        // last selected plan's however long each takes.
        await enqueue { [self] in
            // The stored plan, not the loaded copy: the iPhone may have changed it since the last load.
            guard let stored = try? await snapshot(planID: planID), stored.plan.completedActivityID == nil else {
                if planEdit?.planID == planID { planEdit = nil }
                return
            }
            guard planEdit?.base != stored else { return }
            let estimator = await model.refinedEstimator()
            planEdit = PlanEdit(
                base: stored,
                editor: PlannedWorkoutSheetViewModel(model: model, editing: stored.plan, estimator: estimator, scheduler: nil)
            )
        }.value
    }

    /// Saves what was changed in `edit`; does nothing when nothing was. A plan that changed elsewhere in
    /// the meantime is left as it is. A selected plan moved out of the shown weeks takes the calendar to
    /// its month.
    ///
    /// - Returns: `false` when there was a change and it couldn't be saved.
    @discardableResult
    func save(_ edit: PlanEdit, asOf today: Date = .now) async -> Bool {
        let saved: Bool? = await enqueue { [self] () -> Bool? in
            guard edit.editor.hasUnsavedChanges else { return nil }
            var isOutdated = false
            let saved = await perform("saved", asOf: today) {
                let stored = try await model.stores.planStore.plan(id: edit.planID)
                guard stored == edit.base.plan else {
                    // A deleted plan needs no word about the change still pending for it.
                    isOutdated = stored != nil
                    return nil
                }
                guard await edit.editor.save(asOf: today), let after = try await snapshot(planID: edit.planID) else {
                    throw SaveRefused()
                }
                let change = PlanChange(name: "Change Workout", planID: edit.planID, before: edit.base, after: after)
                edit.base = after
                return change
            }
            if !saved {
                if isOutdated {
                    errorMessage = "The workout changed elsewhere, so your change wasn't saved."
                } else if let message = edit.editor.saveError {
                    errorMessage = message
                }
                // The inspector then shows what is stored.
                if planEdit === edit { planEdit = nil }
                revision += 1
            }
            return saved
        }.value
        guard let saved else { return true }
        let date = edit.editor.date
        if saved, selectedEntryID == edit.planID, !gridRange().contains(date) {
            await showMonth(containing: date, asOf: today)
        }
        return saved
    }

    /// Deletes the plan with `planID`; the workout it schedules stays in the library. A plan that was
    /// done in the meantime is kept.
    ///
    /// - Returns: Whether it was deleted.
    @discardableResult
    public func delete(planID: UUID, asOf today: Date = .now) async -> Bool {
        await change("deleted", asOf: today) { [self] in
            guard let before = try await snapshot(planID: planID), before.plan.completedActivityID == nil else {
                return nil
            }
            try await model.deletePlan(id: planID, asOf: today)
            if planEdit?.planID == planID { planEdit = nil }
            if selectedEntryID == planID { deselect() }
            return PlanChange(name: "Delete Workout", planID: planID, before: before, after: nil)
        }
    }

    /// Deletes the selected plan, race or goal, as the Delete key does, and asks to delete a selected
    /// training plan. Does nothing for a done workout, or a cycle.
    func deleteSelected(asOf today: Date = .now) async {
        if let id = selectedRaceID {
            await delete(raceID: id, asOf: today)
            return
        }
        if let id = selectedGoalID {
            await delete(goalID: id, asOf: today)
            return
        }
        if let id = selectedPlanID {
            askToDelete(trainingPlanID: id)
            return
        }
        if let id = selectedCourseID {
            askToDelete(courseID: id)
            return
        }
        guard let entry = selectedEntry(in: weeks(asOf: today)), canEdit(entry), let planID = entry.planID else { return }
        await delete(planID: planID, asOf: today)
    }
}
