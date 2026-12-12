import Foundation
import Observation
import TrainingCore

/// One course with what its cards show (IOS-158): its elevation and its map, worked out once when it is read. Used by
/// a course's own screen (More ▸ Courses) and by the Planned Workout view, so both show a course alike.
@Observable @MainActor
public final class CourseViewModel {
    /// What there is to show.
    public enum State: Equatable {
        /// Not read yet.
        case loading
        /// The course isn't on this device: deleted, or not yet sent from the other device.
        case missing
        case loaded
        /// It couldn't be read.
        case failed(String)
    }

    private let model: TrainingModel
    public let courseID: UUID
    public private(set) var state: State = .loading
    /// The course, once read.
    public private(set) var course: Course?
    /// Its elevation; `nil` while reading, or for a course without a height at every point.
    public private(set) var elevation: CourseElevation?
    /// Its map; `nil` while reading, or without a map library (or a line to draw).
    public private(set) var map: RouteMapViewModel?
    /// Makes the map of a course read, given by the screen from its map library; `nil` shows no map.
    @ObservationIgnored private let makeMap: (@MainActor (Course) -> RouteMapViewModel?)?

    /// - Parameters:
    ///   - courseID: The course to show.
    ///   - model: The model it is read from.
    ///   - makeMap: Makes its map; `nil` for none.
    public init(courseID: UUID, model: TrainingModel, makeMap: (@MainActor (Course) -> RouteMapViewModel?)? = nil) {
        self.courseID = courseID
        self.model = model
        self.makeMap = makeMap
    }

    /// The course's name as listed, so a rename shows at once wherever the course is (IOS-159); the name read while it
    /// isn't listed; "Course" for one this device doesn't have.
    public var name: String {
        model.courses.first { $0.id == courseID }?.name ?? course?.name ?? TrainingModel.untitledCourseName
    }

    /// Reads the course and works out its elevation and map. A course renamed meanwhile is read again.
    public func load() async {
        do {
            guard let course = try await model.course(id: courseID) else {
                state = .missing
                self.course = nil
                elevation = nil
                map = nil
                return
            }
            // The points haven't changed when only the name did: keep the elevation and the map.
            if course.points != self.course?.points {
                elevation = CourseElevation.make(course: course)
                map = makeMap?(course)
            }
            self.course = course
            state = .loaded
        } catch {
            state = .failed("Couldn't read the course: \(error.localizedDescription)")
        }
    }

    /// The view model to show the course with `courseID`, read again: `current` when it is of that course, else a new
    /// one; `nil` without a course. For a screen whose course can change (a plan's course chosen in its editor).
    ///
    /// - Parameter makeMap: Makes a new one's map; `nil` for none.
    static func loaded(
        _ current: CourseViewModel?, courseID: UUID?, model: TrainingModel,
        makeMap: (@MainActor (Course) -> RouteMapViewModel?)?
    ) async -> CourseViewModel? {
        guard let courseID else { return nil }
        let viewModel = current?.courseID == courseID ? current : CourseViewModel(courseID: courseID, model: model, makeMap: makeMap)
        await viewModel?.load()
        return viewModel
    }

    /// Why there is no elevation for a loaded course, for the place where its card would be.
    public var noElevationText: String? {
        guard state == .loaded, elevation == nil else { return nil }
        return "This course has no heights, so there is no elevation profile yet."
    }
}
