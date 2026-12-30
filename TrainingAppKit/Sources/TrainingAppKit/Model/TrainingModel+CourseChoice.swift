import Foundation
import TrainingCore

extension TrainingModel {
    /// The course a plan has of its own or from its template's default (TRN-56), leaving races out: `nil` for none,
    /// also when the athlete chose none (``PlannedActivity/noCourseID``).
    func ownOrTemplateCourseID(for plan: PlannedActivity) -> UUID? {
        if let own = plan.courseID { return own == PlannedActivity.noCourseID ? nil : own }
        return templateCourseID(for: plan)
    }
}
