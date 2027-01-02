import Foundation
import TrainingCore

/// What the Test Segment rows say about a segment and the course it should lie on (TRN-67), for a workout template and a
/// planned workout alike.
enum TestSegmentText {
    /// Said when a course is refused because it doesn't contain the segment.
    static let courseRefused =
        "This course doesn’t include the test segment, so it wasn’t connected to the test. Choose another course, or change the segment first."

    /// Off the main actor: matching a long segment against a long course takes long enough to stall the form.
    @concurrent
    private static func contains(_ course: Course, _ segment: Course) async -> Bool {
        course.range(of: segment.points) != nil
    }

    /// The warning under the row, or `nil` when there is nothing to warn about: no segment or no course, one that isn't
    /// on this device (it can't be compared), or a course that contains the segment.
    @MainActor
    static func warning(segmentID: UUID?, courseID: UUID?, model: TrainingModel) async -> String? {
        guard let segmentID, segmentID != PlannedActivity.noCourseID,
              let courseID, courseID != PlannedActivity.noCourseID,
              let segment = try? await model.course(id: segmentID),
              let course = try? await model.course(id: courseID),
              await !contains(course, segment) else { return nil }
        return "The test segment isn’t part of “\(course.name)”. Choose another segment, or cut one from the course."
    }
}
