import Foundation
import TrainingCore

/// Changing and deleting a planned workout from the Mac calendar's inspector (MAC-104).
///
/// Nothing here touches the Watch: the iPhone puts the coming days on it when its app is next opened.
extension MonthCalendarViewModel {
    /// A change to a plan that isn't saved yet.
    public struct PlanEdit {
        /// The stored plan as it was when the editing began.
        let original: PlannedActivity
        /// The same editor as the iPhone's sheet.
        let editor: PlannedWorkoutSheetViewModel
    }

    private struct SaveRefused: Error {}

    /// Only a plan still to do, or missed, can be changed or deleted: a done one is history.
    public func canEdit(_ entry: Entry) -> Bool {
        entry.planID != nil && entry.isMovable
    }

    /// The editor for `entry`, while its plan is being edited. It lasts until saved or cancelled, also
    /// while another workout is selected, so that a stray click loses nothing.
    func editor(for entry: Entry) -> PlannedWorkoutSheetViewModel? {
        guard canEdit(entry), let planEdit, planEdit.original.id == entry.planID else { return nil }
        return planEdit.editor
    }

    /// Starts editing the plan of `entry`, in place of any other unsaved change. A plan already being
    /// edited keeps its editor.
    public func startEditing(_ entry: Entry) async {
        guard canEdit(entry), let planID = entry.planID, planEdit?.original.id != planID else { return }
        let estimator = await model.refinedEstimator()
        // The stored plan, not the loaded copy: the iPhone may have changed it since the last load.
        guard let plan = try? await model.stores.planStore.plan(id: planID), plan.completedActivityID == nil else {
            errorMessage = "The workout couldn't be edited: it is no longer planned."
            return
        }
        // Asked twice while the plan was read: the first made the editor.
        guard planEdit?.original.id != planID else { return }
        planEdit = PlanEdit(
            original: plan,
            editor: PlannedWorkoutSheetViewModel(model: model, editing: plan, estimator: estimator, scheduler: nil)
        )
    }

    public func cancelEditing() {
        planEdit = nil
    }

    /// Saves the change being edited. A plan that changed since the editing began, here or on another
    /// device, is left as it is, and the change is dropped. A selected plan moved out of the shown weeks
    /// takes the calendar to its month.
    ///
    /// - Returns: Whether it was saved.
    @discardableResult
    public func saveEdit(asOf today: Date = .now) async -> Bool {
        guard let edit = planEdit else { return false }
        var isOutdated = false
        let saved = await change("saved", asOf: today) {
            guard try await model.stores.planStore.plan(id: edit.original.id) == edit.original else {
                isOutdated = true
                return false
            }
            guard await edit.editor.save(asOf: today) else { throw SaveRefused() }
            endEditing(edit)
            return true
        }
        if isOutdated {
            endEditing(edit)
            errorMessage = "The workout changed while you were editing it, so your changes weren't saved."
        } else if !saved, let message = edit.editor.saveError {
            errorMessage = message
        }
        let date = edit.editor.date
        if saved, selectedEntryID == edit.original.id, !gridRange().contains(date) {
            await showMonth(containing: date, asOf: today)
        }
        return saved
    }

    /// Ends `edit`, unless another one was started while it was being saved.
    private func endEditing(_ edit: PlanEdit) {
        if planEdit?.editor === edit.editor { planEdit = nil }
    }

    /// "Steady on Sat, Sep 20": what deleting the plan of `entry` removes.
    func deletionMessage(for entry: Entry) -> String {
        guard let planID = entry.planID, let plan = plan(id: planID) else { return entry.title }
        let day = plan.date.formatted(
            Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated).month(.abbreviated).day()
        )
        return "\(entry.title) on \(day)"
    }

    /// Deletes the plan with `planID`; the workout it schedules stays in the library. A plan that was
    /// done in the meantime is kept.
    ///
    /// - Returns: Whether it was deleted.
    @discardableResult
    public func delete(planID: UUID, asOf today: Date = .now) async -> Bool {
        await change("deleted", asOf: today) {
            guard let plan = try await model.stores.planStore.plan(id: planID), plan.completedActivityID == nil else {
                return false
            }
            try await model.deletePlan(id: planID, asOf: today)
            if planEdit?.original.id == planID { planEdit = nil }
            if selectedEntryID == planID { deselect() }
            return true
        }
    }
}
