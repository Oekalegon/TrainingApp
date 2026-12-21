import Foundation
import TrainingCore

extension MicroCycleViewModel {
    /// The other times the athlete did the template of the plan `activity` completed (IOS-134), for the activity screen's
    /// planned workout card; `nil` when the activity is linked to no plan, or its workout has no template.
    ///
    /// - Parameter activity: The done activity.
    func templateProgress(for activity: Activity) async -> TemplateProgressResult? {
        guard let planID = activity.linkedPlanID, let plan = model.plans.first(where: { $0.id == planID }) else { return nil }
        return await TemplateProgressLoader.load(for: plan, activity: activity, model: model)
    }
}
