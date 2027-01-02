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

    // MARK: - From an activity (IOS-164)

    /// Makes a course of the done workout's track, named as the calendar shows it, and selects the course, which the
    /// inspector then shows; ``CoursesViewModel/errorMessage`` says why when there is none to make.
    ///
    /// - Returns: Whether a course was made.
    @discardableResult
    func saveCourse(fromActivityID id: UUID, named name: String, asOf today: Date = .now) async -> Bool {
        guard let activity = await activity(id: id) else { return false }
        guard let course = await courses.saveCourse(from: activity, named: name, asOf: today) else { return false }
        // The course in the inspector says where it went; no note is needed.
        courses.savedCourse = nil
        select(courseID: course.id)
        return true
    }

    /// "Use Route as Course": makes a course of the copied workout's track and gives it to the copy, as one change that
    /// Command-Z takes back (the course itself stays in the list, as courses live outside the plans' undo).
    ///
    /// - Returns: Whether the copy has the course.
    @discardableResult
    func useRouteAsCourse(asOf today: Date = .now) async -> Bool {
        guard let question = routeCourseQuestion else { return false }
        routeCourseQuestion = nil
        // The copy may have been undone while the question was up: then no course is made for it.
        guard (try? await model.stores.planStore.plan(id: question.planID)) != nil,
              let activity = await activity(id: question.activityID) else { return false }
        let course: Course
        do {
            course = try await CoursesViewModel.saveCourse(from: activity, named: question.title, into: model, asOf: today)
        } catch {
            courses.errorMessage = CoursesViewModel.fromActivityErrorText(error)
            return false
        }
        return await change("given its course", asOf: today) { [self] in
            // The copy may have been undone meanwhile.
            guard let before = try await snapshot(planID: question.planID) else { return nil }
            var plan = before.plan
            // A route that doesn't pass the copy's own test segment isn't connected to it (TRN-67).
            if await TestSegmentText.warning(segmentID: plan.testSegmentID, courseID: course.id, model: model) != nil {
                courses.errorMessage = TestSegmentText.courseRefused
                return nil
            }
            plan.courseID = course.id
            try await model.add(plan, asOf: today)
            return PlanChange(
                name: "Use Route as Course", planID: plan.id, before: before, after: try await snapshot(planID: plan.id))
        }
    }

    /// The question for a copy of the done workout `activityID`, or `nil` when it has no route here to ask about.
    func routeQuestion(copyID: UUID, activityID: UUID, workoutID: UUID) async throws -> RouteCourseQuestion? {
        guard let activity = await activity(id: activityID) else { return nil }
        var hasRoute = try await model.route(activityID: activityID) != nil
        if !hasRoute {
            for part in try await model.components(ofJoinedActivity: activityID) where !hasRoute {
                hasRoute = try await model.route(activityID: part.id) != nil
            }
        }
        guard hasRoute else { return nil }
        let workoutName = model.workouts.first { $0.id == workoutID }?.name
        let title = activity.title ?? workoutName.flatMap { $0.isEmpty ? nil : $0 } ?? activity.sport.displayName
        return RouteCourseQuestion(planID: copyID, activityID: activityID, title: title)
    }

    /// The activity, loaded or from the store.
    private func activity(id: UUID) async -> Activity? {
        if let loaded = model.activities.first(where: { $0.id == id }) { return loaded }
        return try? await model.stores.activityStore.activity(id: id)
    }
}

/// Whether the route of a copied done workout becomes the copy's course (IOS-164).
struct RouteCourseQuestion: Equatable, Sendable {
    /// The copy.
    let planID: UUID
    /// The done workout whose route it would be.
    let activityID: UUID
    /// The done workout's name, which the course takes.
    let title: String
}
