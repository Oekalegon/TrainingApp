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

    /// The performance test `activity` completed, with what changed since the last comparable one (TRN-64); `nil` when it
    /// wasn't one. The activity as loaded now is measured, so a tag or link changed since the screen opened counts.
    func performanceTest(for activity: Activity) async -> PerformanceTestSummary? {
        let activity = model.activities.first { $0.id == activity.id } ?? activity
        return await PerformanceTestLoader.load(forActivity: activity, model: model, calendar: calendar)
    }
}
