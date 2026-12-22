import Foundation
import os
import TrainingCore

/// What the activity screen's "Matched Workouts" shows for a done activity (IOS-134): the graph, or, for a workout made
/// from a template that has none, a line saying why.
struct TemplateProgressResult: Equatable {
    /// The graph; `nil` when fewer than two runs have a grade-adjusted pace.
    let charts: TemplateProgressCharts?
    /// Why there are no graphs; `nil` when there are, or when the workout has no template.
    let hint: String?
}

/// Reads the other times the athlete did a plan's template, for the activity that completed it (IOS-134).
enum TemplateProgressLoader {
    private static let logger = Logger(subsystem: "TrainingApp", category: "TemplateProgression")

    /// The graphs for a done `activity`, finding the plan it completed itself; `nil` when it is linked to no plan.
    ///
    /// The loaded window holds only the weeks around today, but an older activity is as good a subject, so a plan outside
    /// it is read from the store. Shared by the iPhone's activity screen and the Mac's info panel.
    ///
    /// - Parameters:
    ///   - activity: The done activity.
    ///   - model: Where the plans and runs are read from.
    @MainActor
    static func load(forActivity activity: Activity, model: TrainingModel) async -> TemplateProgressResult? {
        guard let planID = activity.linkedPlanID else { return nil }
        var found = model.plans.first { $0.id == planID }
        if found == nil {
            found = (try? await model.stores.planStore.plans(in: .distantPast ... .distantFuture))?.first { $0.id == planID }
        }
        guard let plan = found else { return nil }
        return await load(for: plan, activity: activity, model: model)
    }

    /// The graphs for `activity`, the run of `plan`, or `nil` for nothing to show.
    ///
    /// `nil` for a workout without a template (the kit returns at once) and when the read fails, which is logged; the
    /// activity screen then has no section rather than a wrong one.
    ///
    /// - Parameters:
    ///   - plan: The plan `activity` completed; its workout decides the template and the sport.
    ///   - activity: The done activity, whose run is marked in each graph.
    ///   - model: Where the plans and runs are read from.
    ///   - distanceSystem: Kilometres or miles for the pace; the caller's choice, so tests don't depend on the device.
    @MainActor
    static func load(
        for plan: PlannedActivity, activity: Activity, model: TrainingModel, distanceSystem: DistanceSystem = .deviceDefault
    ) async -> TemplateProgressResult? {
        guard let workout = model.workouts.first(where: { $0.id == plan.workoutID }), workout.templateID != nil else { return nil }
        do {
            let progression = try await model.templateProgression(for: plan)
            let charts = TemplateProgressCharts(
                progression: progression, thisActivityID: activity.id,
                measure: ActivityPaceMeasure(sport: workout.sport, system: distanceSystem))
            return TemplateProgressResult(charts: charts, hint: charts == nil ? TemplateProgressCharts.hint(for: progression) : nil)
        } catch {
            logger.error("Template progression failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
