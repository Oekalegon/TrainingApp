import Foundation
import TrainingCore

extension MicroCycleViewModel {
    /// The other times the athlete did the template of the plan `activity` completed (IOS-134), for the activity screen's
    /// planned workout card; `nil` when the activity is linked to no plan (found even outside the loaded window), or its workout has no template.
    ///
    /// - Parameter activity: The done activity.
    func templateProgress(for activity: Activity) async -> TemplateProgressResult? {
        guard let planID = activity.linkedPlanID else { return nil }
        // The loaded window holds only the weeks around today, but an older activity is as good a subject, so a plan outside
        // it is read from the store.
        var found = model.plans.first { $0.id == planID }
        if found == nil {
            found = (try? await model.stores.planStore.plans(in: .distantPast ... .distantFuture))?.first { $0.id == planID }
        }
        guard let plan = found else { return nil }
        return await TemplateProgressLoader.load(for: plan, activity: activity, model: model)
    }
}
