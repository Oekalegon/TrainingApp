import Foundation
import TrainingCore

extension PlannedWorkoutDetailViewModel {
    /// Reads the other times the athlete did this plan's template into ``progressionCharts`` (IOS-134).
    ///
    /// The plan and its workout are captured before the read, and the result is dropped if the plan has changed meanwhile
    /// (an edit that moves it to another workout), so the card never shows another workout's runs. A failed read is logged
    /// and leaves no card. Cheap for a workout without a template: the kit returns at once.
    ///
    /// - Parameter distanceSystem: Kilometres or miles for the pace; the caller's choice, so tests don't depend on the device.
    func loadProgression(distanceSystem: DistanceSystem = .deviceDefault) async {
        let requested = plan
        guard let workout else {
            progressionCharts = nil
            progressionHint = nil
            return
        }
        do {
            let progression = try await model.templateProgression(for: requested)
            guard plan.workoutID == requested.workoutID, plan.completedActivityID == requested.completedActivityID else { return }
            progressionCharts = TemplateProgressCharts(
                progression: progression, thisActivityID: requested.completedActivityID,
                measure: ActivityPaceMeasure(sport: workout.sport, system: distanceSystem))
            progressionHint = progressionCharts == nil && workout.templateID != nil
                ? TemplateProgressCharts.hint(for: progression) : nil
        } catch {
            Self.logger.error("Template progression failed: \(error.localizedDescription, privacy: .public)")
            progressionCharts = nil
            progressionHint = nil
        }
    }
}
