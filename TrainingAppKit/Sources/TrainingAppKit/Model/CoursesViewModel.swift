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
    /// The course just made of an activity (IOS-164), for a note that says where it went; cleared when that closes.
    public var savedCourse: CourseSummary?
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

    /// Deletes a course and takes it off the planned workouts, races and workout templates that had it.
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
    ///
    /// A file without heights gets them from the map blocks' height grids where they are here (IOS-163).
    static func importCourse(
        from url: URL, into model: TrainingModel, asOf now: Date, heights: HeightLookup? = .app
    ) async throws -> Course {
        let course = try CourseGPXReader.course(contentsOf: url, now: now)
        return try await model.save(await CourseHeights.completed(course, lookup: heights), asOf: now)
    }

    /// What is said when a GPX file couldn't be added.
    static func importErrorText(_ error: Error) -> String {
        if let error = error as? CourseGPXReader.ReadError, let text = error.errorDescription { return text }
        return "Couldn't add the course: \(error.localizedDescription)"
    }

    // MARK: - Drawn (IOS-162)

    /// Saves the course of `drawing`: a new drawn course, or the changed one with its new line and name. The course, or
    /// `nil` with ``errorMessage`` set.
    /// Points still without a height get one from the height grids if they are here now (IOS-163).
    @discardableResult
    func saveDrawing(
        _ drawing: CourseDrawing, named name: String, asOf now: Date = .now, heights: HeightLookup? = .app
    ) async -> Course? {
        guard !isImporting else { return nil }
        guard let drawn = drawing.course(named: name, now: now) else {
            errorMessage = "A course needs at least two points."
            return nil
        }
        isImporting = true
        defer { isImporting = false }
        let course = await CourseHeights.completed(drawn, lookup: heights)
        do {
            return try await model.save(course, asOf: now)
        } catch {
            errorMessage = "Couldn't save the course: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - From an activity (IOS-164)

    /// Makes a course of `activity`'s track and adds it; the course, or `nil` with ``errorMessage`` set. Sets
    /// ``savedCourse`` for the note that says where it went.
    ///
    /// - Parameter name: The activity's name as it is shown, which the course takes.
    @discardableResult
    public func saveCourse(from activity: Activity, named name: String, asOf now: Date = .now) async -> Course? {
        guard !isImporting else { return nil }
        isImporting = true
        defer { isImporting = false }
        do {
            let course = try await Self.saveCourse(from: activity, named: name, into: model, asOf: now)
            savedCourse = course.summary
            return course
        } catch {
            errorMessage = Self.fromActivityErrorText(error)
            return nil
        }
    }

    /// Why an activity has no course to make: it has no route here.
    enum FromActivityError: Error, Equatable {
        case noRoute
    }

    static func saveCourse(from activity: Activity, named name: String, into model: TrainingModel, asOf now: Date) async throws -> Course {
        guard let course = try await CourseFromActivity.make(of: activity, named: name, model: model, now: now) else {
            throw FromActivityError.noRoute
        }
        return try await model.save(course, asOf: now)
    }

    static func fromActivityErrorText(_ error: Error) -> String {
        if error as? FromActivityError == .noRoute {
            return "This activity has no route on this device, so there's no course to make of it."
        }
        return "Couldn't make the course: \(error.localizedDescription)"
    }

    /// An activity a course can be made of, for "New Course from Activity…".
    public struct RouteChoice: Identifiable, Equatable, Sendable {
        public let activity: Activity
        /// Its name as the calendar shows it, which the course takes.
        public let title: String
        public var id: UUID { activity.id }

        public static func == (lhs: RouteChoice, rhs: RouteChoice) -> Bool {
            lhs.activity.id == rhs.activity.id && lhs.title == rhs.title
        }
    }

    /// How far back "New Course from Activity…" looks.
    static let choiceDays = 365

    /// The activities of the last year that have a route on this device, their own or their parts', newest first.
    public func routeChoices(asOf today: Date = .now) async -> [RouteChoice] {
        do {
            guard let routeStore = model.stores.routeStore else { return [] }
            let withRoute = try await routeStore.activityIDsWithRoute()
            guard !withRoute.isEmpty else { return [] }
            let start = today.addingTimeInterval(-Double(Self.choiceDays) * 86_400)
            let activities = try await model.stores.activityStore.activities(in: start...today)
            let workoutNames = Dictionary(model.workouts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            var choices: [RouteChoice] = []
            for activity in activities.sorted(by: { $0.start > $1.start }) {
                var hasRoute = withRoute.contains(activity.id)
                if !hasRoute {
                    hasRoute = try await model.components(ofJoinedActivity: activity.id).contains { withRoute.contains($0.id) }
                }
                guard hasRoute else { continue }
                // The linked plan by its id: it may lie on another day than the activity.
                var planName: String?
                if let planID = activity.linkedPlanID, let plan = try await model.stores.planStore.plan(id: planID) {
                    planName = workoutNames[plan.workoutID].flatMap { $0.isEmpty ? nil : $0 }
                }
                choices.append(RouteChoice(activity: activity, title: activity.title ?? planName ?? activity.sport.displayName))
            }
            return choices
        } catch {
            errorMessage = "The activities couldn't be read: \(error.localizedDescription)"
            return []
        }
    }
}
