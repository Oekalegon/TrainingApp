import Foundation
import Observation
import TrainingCore

/// More ▸ Courses on the iPhone (IOS-158): the athlete's courses by name, with their length, added from GPX files,
/// renamed and deleted. The list is ``TrainingModel/courses``, so it follows a course added from a planned workout's
/// sheet or a race's form as well.
@Observable @MainActor
public final class CoursesViewModel {
    let model: TrainingModel
    private let system: DistanceSystem
    /// What went wrong with the last import or change, for an alert.
    public var errorMessage: String?
    /// Whether an import is running, so a second tap doesn't read the file twice.
    public private(set) var isImporting = false

    public init(model: TrainingModel, system: DistanceSystem = .deviceDefault) {
        self.model = model
        self.system = system
    }

    /// The courses, by name.
    public var courses: [CourseSummary] { model.courses }

    /// "12.4 km".
    public func distanceText(_ course: CourseSummary) -> String {
        ActivityDistanceTrack.axisText(meters: course.distanceMeters, in: system)
    }

    /// "12.4 km · Drawn", or the length alone for a course from a GPX file.
    public func detailText(_ course: CourseSummary) -> String {
        course.source == .drawn ? "\(distanceText(course)) · Drawn" : distanceText(course)
    }

    /// Reads the GPX file at `url` and adds its course; the course, or `nil` with ``errorMessage`` set.
    @discardableResult
    public func importCourse(from url: URL, asOf now: Date = .now) async -> Course? {
        guard !isImporting else { return nil }
        isImporting = true
        defer { isImporting = false }
        do {
            return try await Self.importCourse(from: url, into: model, asOf: now)
        } catch {
            errorMessage = Self.importErrorText(error)
            return nil
        }
    }

    /// Whether `name` can be a course's new name: not blank, which the model would save as "Course".
    static func isValidName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Renames a course; `false`, with ``errorMessage`` set, when the store fails. A blank name changes nothing.
    public func rename(_ course: CourseSummary, to name: String, asOf now: Date = .now) async -> Bool {
        guard Self.isValidName(name) else { return false }
        do {
            try await model.renameCourse(id: course.id, to: name, asOf: now)
            return true
        } catch {
            errorMessage = "Couldn't rename the course: \(error.localizedDescription)"
            return false
        }
    }

    /// Deletes a course and takes it off the planned workouts and races that had it.
    public func delete(_ course: CourseSummary, asOf now: Date = .now) async -> Bool {
        do {
            try await model.deleteCourse(id: course.id, asOf: now)
            return true
        } catch {
            errorMessage = "Couldn't delete the course: \(error.localizedDescription)"
            return false
        }
    }

    /// Reads the GPX file at `url` and saves its course in `model`: one place for the Courses list and the planned
    /// workout and race forms, so a course is read and named alike wherever it is added.
    ///
    /// - Throws: ``CourseGPXReader/ReadError``, or what saving throws.
    static func importCourse(from url: URL, into model: TrainingModel, asOf now: Date) async throws -> Course {
        let course = try CourseGPXReader.course(contentsOf: url, now: now)
        return try await model.save(course, asOf: now)
    }

    /// What is said when a GPX file couldn't be added.
    static func importErrorText(_ error: Error) -> String {
        if let error = error as? CourseGPXReader.ReadError, let text = error.errorDescription { return text }
        return "Couldn't add the course: \(error.localizedDescription)"
    }
}
