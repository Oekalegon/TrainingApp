import Foundation
import TrainingCore

/// Planning a new workout on a day of the Mac calendar (MAC-104). Choosing the workout stores the plan at
/// once, selected, to adjust in the inspector; undo removes it. As with changes, nothing touches the Watch.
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

    /// Whether a workout is being chosen for `day`, which the calendar marks.
    func isPlanningDay(_ day: Date) -> Bool {
        planningDay.map { calendar.isDate($0, inSameDayAs: day) } ?? false
    }

    /// Brings up the choice of a workout for `day` in the inspector. Nothing is stored yet.
    public func startPlanning(on day: Date, asOf today: Date = .now) {
        guard canPlan(on: day, asOf: today) else { return }
        deselect()
        planningDay = day
        requestInspector()
    }

    public func cancelPlanning() {
        planningDay = nil
    }

    /// Plans the library's workout with `templateID` on `day`, with its default values.
    ///
    /// - Returns: Whether the plan was added.
    @discardableResult
    func plan(templateID: UUID, on day: Date, asOf today: Date = .now) async -> Bool {
        await createPlan(on: day, asOf: today) { editor in
            guard let template = editor.templates.first(where: { $0.id == templateID }) else { return false }
            editor.selectedTemplate = template
            return true
        }
    }

    /// Plans the workout picked from the ranked list on `day`, with the values it was ranked with.
    ///
    /// - Returns: Whether the plan was added.
    @discardableResult
    func plan(_ ranked: RankedWorkout, on day: Date, asOf today: Date = .now) async -> Bool {
        await createPlan(on: day, asOf: today) { editor in
            editor.choose(ranked)
            return true
        }
    }

    /// Stores a new plan on `day` with what `choose` picks, and selects it, going to its month when the
    /// calendar doesn't show its day. One at a time, so that a double click plans once.
    private func createPlan(
        on day: Date, asOf today: Date, _ choose: @escaping @MainActor (PlannedWorkoutSheetViewModel) -> Bool
    ) async -> Bool {
        guard !isCreating else { return false }
        // Possible when the choice was left open over midnight.
        guard canPlan(on: day, asOf: today) else {
            errorMessage = "That day has passed: pick today or a later day."
            return false
        }
        isCreating = true
        defer { isCreating = false }
        let estimator = await model.refinedEstimator()
        let editor = PlannedWorkoutSheetViewModel(model: model, date: day, estimator: estimator, scheduler: nil)
        guard choose(editor) else { return false }
        var added: UUID?
        let saved = await change("added", asOf: today) { [self] in
            guard await editor.save(asOf: today), let id = editor.savedPlanID, let after = try await snapshot(planID: id)
            else { throw SaveRefused() }
            added = id
            return PlanChange(name: "Plan Workout", planID: id, before: nil, after: after, madeWorkout: true)
        }
        guard saved, let added else {
            if let message = editor.saveError { errorMessage = message }
            return false
        }
        if !gridRange().contains(day) {
            await showMonth(containing: day, asOf: today)
        }
        select(planID: added)
        return true
    }
}
