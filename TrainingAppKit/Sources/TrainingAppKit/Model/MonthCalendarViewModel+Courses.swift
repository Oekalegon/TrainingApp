import Foundation
import TrainingCore

/// Courses on the Mac (IOS-159): the Courses side of the library panel, a course in the inspector, and the course of a
/// planned workout. Adding, renaming and deleting go through ``courses``, as on the iPhone; none of it is undone with
/// Command-Z, as courses live outside the plans' undo.
extension MonthCalendarViewModel {
    /// Selects the course for the inspector.
    func select(courseID: UUID) {
        deselect()
        selectedCourseID = courseID
        requestInspector()
    }

    /// The selected course, while it is in the list.
    var selectedCourse: CourseSummary? {
        selectedCourseID.flatMap { id in courses.courses.first { $0.id == id } }
    }

    /// Adds the courses of the GPX files at `urls`, as from the add button or dropped on the Courses side, and selects
    /// the last one added. A file that can't be read leaves the others; ``CoursesViewModel/errorMessage`` says why.
    ///
    /// - Returns: How many were added.
    @discardableResult
    func importCourses(from urls: [URL], asOf today: Date = .now) async -> Int {
        // One at a time: the files of a second drop would each be turned away while the first is read.
        guard !courses.isImporting else {
            courses.errorMessage = "Courses are still being added. Try again when they are."
            return 0
        }
        var added: Course?
        var count = 0
        for url in urls {
            if let course = await courses.importCourse(from: url, asOf: today) {
                added = course
                count += 1
            }
        }
        if let added { select(courseID: added.id) }
        return count
    }

    /// Asks to delete the course with `id`, which ``courseToDelete`` shows.
    func askToDelete(courseID id: UUID) {
        courseToDelete = courses.courses.first { $0.id == id }
    }

    /// Deletes the course, takes it off its plans and races, and reloads the calendar, whose inspector shows them.
    ///
    /// - Returns: Whether it was deleted.
    @discardableResult
    func deleteCourse(_ course: CourseSummary, asOf today: Date = .now) async -> Bool {
        guard await courses.delete(course, asOf: today) else { return false }
        if selectedCourseID == course.id { deselect() }
        await load(asOf: today)
        return true
    }

    /// Renames the course; `false`, with ``CoursesViewModel/errorMessage`` set, when it couldn't be.
    @discardableResult
    func rename(courseID id: UUID, to name: String, asOf today: Date = .now) async -> Bool {
        guard let course = courses.courses.first(where: { $0.id == id }) else { return false }
        guard name.trimmingCharacters(in: .whitespacesAndNewlines) != course.name else { return true }
        return await courses.rename(course, to: name, asOf: today)
    }

    /// The courses whose name holds `query`, all of them for an empty one.
    func courses(matching query: String) -> [CourseSummary] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return courses.courses }
        return courses.courses.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    /// The GPX files among `urls`, as dropped on the Courses side: other files are left alone.
    static func gpxFiles(in urls: [URL]) -> [URL] {
        urls.filter { $0.pathExtension.lowercased() == "gpx" }
    }

    /// The course the plan with `planID` is run on: its own, else that of the most important race on its day.
    func courseID(ofPlanID planID: UUID) -> UUID? {
        guard let plan = plan(id: planID) else { return nil }
        return model.courseID(for: plan, calendar: calendar)
    }
}
