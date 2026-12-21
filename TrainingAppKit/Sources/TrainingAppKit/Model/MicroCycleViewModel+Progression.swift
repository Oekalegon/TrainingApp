import Foundation
import TrainingCore

extension MicroCycleViewModel {
    /// The other times the athlete did the template of the plan `activity` completed (IOS-134), for the activity screen's
    /// planned workout card; `nil` when the activity is linked to no plan (found even outside the loaded window), or its workout has no template.
    ///
    /// - Parameter activity: The done activity.
    func templateProgress(for activity: Activity) async -> TemplateProgressResult? {
        await TemplateProgressLoader.load(forActivity: activity, model: model)
    }
}
