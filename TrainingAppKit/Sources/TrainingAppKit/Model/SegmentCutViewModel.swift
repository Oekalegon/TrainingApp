import Foundation
import Observation
import TrainingCore

/// The "Cut from Course" sheet (TRN-67): the athlete sets where a test segment starts and ends on a course, and it is
/// saved as a course of its own.
@Observable @MainActor
final class SegmentCutViewModel: Identifiable {
    /// The shortest segment that can be cut, in metres.
    static let minimumMeters = 100.0

    private let model: TrainingModel
    /// The course cut from.
    let courseID: UUID
    private(set) var course: Course?
    private(set) var elevation: CourseElevation?
    /// Where the segment starts and ends, in metres along the course.
    private(set) var start = 0.0
    private(set) var end = 0.0
    /// The new segment's name.
    var name = ""
    /// Why the course couldn't be read or the segment saved.
    var error: String?
    private(set) var isSaving = false
    /// Takes the saved segment.
    @ObservationIgnored let onCut: @MainActor (UUID) async -> Void

    init(courseID: UUID, model: TrainingModel, onCut: @escaping @MainActor (UUID) async -> Void) {
        self.courseID = courseID
        self.model = model
        self.onCut = onCut
    }

    /// The course's length, worked out once: measuring it goes over every point, and a slider asks at every move.
    private(set) var length = 0.0
    var segmentMeters: Double { max(end - start, 0) }
    var canSave: Bool { course != nil && !isSaving && segmentMeters > 0 }

    func load() async {
        guard course == nil else { return }
        do {
            guard let course = try await model.course(id: courseID) else {
                error = "This course isn’t on this device."
                return
            }
            self.course = course
            elevation = CourseElevation.make(course: course)
            length = course.distanceMeters
            end = length
            name = "\(course.name) – test segment"
        } catch {
            self.error = "Couldn’t read the course: \(error.localizedDescription)"
        }
    }

    /// Moves the start, keeping at least ``minimumMeters`` before the end.
    func setStart(_ meters: Double) {
        start = min(max(meters, 0), max(end - Self.minimumMeters, 0))
    }

    /// Moves the end, keeping at least ``minimumMeters`` after the start.
    func setEnd(_ meters: Double) {
        end = max(min(meters, length), min(start + Self.minimumMeters, length))
    }

    /// Saves the segment and hands it to ``onCut``.
    ///
    /// - Returns: Whether it was saved.
    func save() async -> Bool {
        guard canSave else { return false }
        isSaving = true
        defer { isSaving = false }
        do {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let segment = try await model.makeTestSegment(
                from: courseID, start: start, end: end, name: trimmed.isEmpty ? nil : trimmed)
            await onCut(segment.id)
            return true
        } catch {
            self.error = "Couldn’t save the segment: \(error.localizedDescription)"
            return false
        }
    }
}
