import Foundation
import TrainingCore

/// Planning a new workout on a day of the Mac calendar (MAC-104), in the inspector.
///
/// The unsaved new plan, ``planDraft``, shows there whenever no workout is selected, so that looking at
/// another workout loses nothing. As with changes, nothing here touches the Watch.
extension MonthCalendarViewModel {
    private struct SaveRefused: Error {}

    /// Workouts are planned for today or later.
    public func canPlan(on day: Date, asOf today: Date = .now) -> Bool {
        calendar.startOfDay(for: day) >= calendar.startOfDay(for: today)
    }

    /// The day the toolbar's button plans on: today, or the first day of a month still to come.
    func defaultPlanningDay(asOf today: Date = .now) -> Date {
        max(month, calendar.startOfDay(for: today))
    }

    /// Whether the new plan being made is for `day`, which the calendar marks.
    func isDraftDay(_ day: Date) -> Bool {
        planDraft.map { calendar.isDate($0.date, inSameDayAs: day) } ?? false
    }

    /// Starts a new plan on `day` and brings it up in the inspector. One already being made moves to
    /// `day` instead, keeping what was chosen for it.
    public func startPlanning(on day: Date, asOf today: Date = .now) async {
        // Not while the draft is being saved: it would be dropped with whatever was changed in it.
        guard canPlan(on: day, asOf: today), planDraft?.isSaving != true else { return }
        if planDraft == nil {
            let estimator = await model.refinedEstimator()
            // Asked twice while the estimator was made: the first made the draft.
            if planDraft == nil {
                planDraft = PlannedWorkoutSheetViewModel(model: model, date: day, estimator: estimator, scheduler: nil)
            }
        }
        planDraft?.date = day
        deselect()
        requestInspector()
    }

    public func cancelPlanning() {
        planDraft = nil
    }

    /// Adds the new plan and selects it, going to its month when the calendar doesn't show its day.
    ///
    /// - Returns: Whether it was added.
    @discardableResult
    public func saveDraft(asOf today: Date = .now) async -> Bool {
        guard let draft = planDraft, draft.canSave else { return false }
        let date = draft.date
        // Possible when the draft was left open over midnight.
        guard canPlan(on: date, asOf: today) else {
            errorMessage = "That day has passed: pick today or a later day."
            return false
        }
        let day = calendar.startOfDay(for: date)
        let wholeDay = day...(calendar.date(byAdding: .day, value: 1, to: day) ?? day).addingTimeInterval(-1)
        var added: UUID?
        let saved = await change("added", asOf: today) {
            let before = Set(try await model.stores.activePlannedActivities(in: wholeDay).map(\.id))
            guard await draft.save(asOf: today) else { throw SaveRefused() }
            planDraft = nil
            added = try await model.stores.activePlannedActivities(in: wholeDay).first { !before.contains($0.id) }?.id
            return true
        }
        guard saved else {
            if let message = draft.saveError { errorMessage = message }
            return false
        }
        if !gridRange().contains(date) {
            await showMonth(containing: date, asOf: today)
        }
        if let added { select(planID: added) }
        return true
    }
}
