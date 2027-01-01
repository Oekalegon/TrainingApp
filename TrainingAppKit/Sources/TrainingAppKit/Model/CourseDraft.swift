import Foundation
import Observation
import TrainingCore

/// A course being drawn or changed on the Mac (APP-84), which has no Save button: a new one is saved once it has two
/// points, as "New Course 1" and so on until renamed, and either kind again at every change of its line or name. A new one
/// is cancelled by deleting it.
@Observable @MainActor
final class CourseDraft {
    let drawing: CourseDrawing
    let courses: CoursesViewModel
    /// The name in the panel's field; stored with ``rename()`` or the next change of the line.
    var name: String
    /// Whether the course is in the list: an existing one, or a new one that has had two points.
    private(set) var isSaved = false
    /// The name the course was last saved with.
    private(set) var savedName: String
    private let heights: HeightLookup?
    /// The saves, one after another.
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var isDiscarded = false
    /// The line as it was last stored, so that nothing is written until something changes.
    @ObservationIgnored private var savedLine: [CoursePoint]

    var courseID: UUID { drawing.original?.id ?? drawing.newCourseID }
    var isNew: Bool { drawing.original == nil }
    /// Whether this is a course, or is about to be one: saved, or with two points down or on their way.
    var willBeSaved: Bool { isSaved || drawing.anchors.count + drawing.pendingChanges >= 2 }

    /// - Parameters:
    ///   - course: The course to change; `nil` draws a new one.
    ///   - reserved: Names a new course doesn't take besides those in the list, as of one still being saved.
    init(courses: CoursesViewModel, editing course: Course? = nil, reserved: [String] = [], heights: HeightLookup? = .app) {
        self.courses = courses
        self.heights = heights
        let drawing = course.map { CourseDrawing.editing($0, pathFinder: nil) } ?? CourseDrawing(pathFinder: nil)
        self.drawing = drawing
        let name = course?.name ?? Self.nextName(among: courses.courses.map(\.name) + reserved)
        self.name = name
        savedName = name
        isSaved = course != nil
        savedLine = course == nil ? [] : drawing.points
        drawing.didChange = { [weak self] in self?.save() }
    }

    /// "New Course 3": one more than the highest such name among `names`.
    static func nextName(among names: [String]) -> String {
        let prefix = "New Course "
        let highest = names.compactMap { $0.hasPrefix(prefix) ? Int($0.dropFirst(prefix.count)) : nil }.max() ?? 0
        return "\(prefix)\(highest + 1)"
    }

    /// Stores the name in the field; a blank one goes back to the last.
    func rename() {
        guard CoursesViewModel.isValidName(name) else {
            name = savedName
            return
        }
        save()
    }

    /// Saves what is there, after the saves before it. A line of one point is not a course, and is left as last saved.
    func save() {
        let previous = saving
        saving = Task {
            await previous?.value
            await write()
        }
    }

    /// The drawing is over: waits for the points still being routed, and saves.
    func finish() async {
        await drawing.settled()
        rename()
        await settled()
    }

    /// Nothing more is saved, as when the course was deleted.
    func discard() {
        isDiscarded = true
    }

    /// Waits for the saves asked for so far.
    func settled() async {
        await saving?.value
    }

    private func write() async {
        guard !isDiscarded else { return }
        do {
            if isSaved {
                // Deleted meanwhile: it stays deleted. Renamed elsewhere: that name holds, unless one was typed here.
                guard let stored = try await courses.model.course(id: courseID) else { return discard() }
                if stored.name != savedName {
                    if name == savedName { name = stored.name }
                    savedName = stored.name
                }
            }
            let named = CoursesViewModel.isValidName(name) ? name : savedName
            let line = drawing.points
            guard line != savedLine || named != savedName, var course = drawing.course(named: named, now: .now) else { return }
            // Only renamed: the stored line stays, not the drawing's copy of it.
            if line == savedLine, let stored = try await courses.model.course(id: courseID) { course.points = stored.points }
            let completed = await CourseHeights.completed(course, lookup: heights)
            guard !isDiscarded else { return }
            // Deleted while the heights were looked up.
            if isSaved, try await courses.model.course(id: courseID) == nil { return discard() }
            savedName = try await courses.model.save(completed, asOf: .now).name
            // A new course given up while its first save was under way.
            if isDiscarded, !isSaved { return try await courses.model.deleteCourse(id: courseID, asOf: .now) }
            savedLine = line
            isSaved = true
        } catch {
            courses.errorMessage = "Couldn't save the course: \(error.localizedDescription)"
        }
    }
}
