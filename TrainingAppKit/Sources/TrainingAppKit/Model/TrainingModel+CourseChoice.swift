import Foundation
import TrainingCore

extension TrainingModel {
    /// The course a plan has of its own or from its template's default (TRN-56), leaving races out: `nil` for none,
    /// also when the athlete chose none (``PlannedActivity/noCourseID``).
    func ownOrTemplateCourseID(for plan: PlannedActivity) -> UUID? {
        if let own = plan.courseID { return own == PlannedActivity.noCourseID ? nil : own }
        return templateCourseID(for: plan)
    }

    /// ``courseID(for:calendar:)`` for a plan of any date, with `races` read from the whole store: the model's own
    /// lookup sees the loaded races only.
    func courseID(for plan: PlannedActivity, among races: [Race], calendar: Calendar) -> UUID? {
        if plan.courseID != nil || templateCourseID(for: plan) != nil { return ownOrTemplateCourseID(for: plan) }
        let priorities = RacePriority.allCases
        return races
            .filter { $0.courseID != nil && calendar.isDate($0.date, inSameDayAs: plan.date) }
            .min { priorities.firstIndex(of: $0.priority) ?? .max < priorities.firstIndex(of: $1.priority) ?? .max }?
            .courseID
    }
}
