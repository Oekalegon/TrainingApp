import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("A course from an activity's track (IOS-164)")
struct CourseFromActivityTests {
    /// Tuesday 14 November 2023, 22:13 UTC.
    private let today = Date(timeIntervalSince1970: 1_700_000_000)

    private func day(_ offset: Int) -> Date { today.addingTimeInterval(Double(offset) * 86400) }

    private let steady = StructuredWorkout(
        name: "Steady", sport: .running,
        blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(3600), target: .heartRateZone(2))])]
    )

    private func run(on date: Date, title: String? = nil, linkedTo planID: UUID? = nil) -> Activity {
        var activity = Activity(source: .healthKit(UUID()), sport: .running, start: date, duration: 600, distanceMeters: 2000)
        activity.title = title
        activity.linkedPlanID = planID
        activity.elevationSamples = [
            ElevationSample(time: date, meters: 10), ElevationSample(time: date.addingTimeInterval(20), meters: 30),
        ]
        return activity
    }

    private func route(of activity: Activity, count: Int = 3, from offset: TimeInterval = 0) -> ActivityRoute {
        ActivityRoute(activityID: activity.id, points: (0..<count).map {
            RoutePoint(
                latitude: 52.09 + Double($0) * 0.001, longitude: 5.12, altitude: 99,
                timestamp: activity.start.addingTimeInterval(offset + Double($0) * 10))
        })
    }

    private func stores(_ store: InMemoryStore) -> StoreSet {
        StoreSet(
            activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store,
            athleteStore: store, trainingPlanStore: store, routeStore: store, courseStore: store
        )
    }

    // MARK: The course

    @Test("the route's points with the activity's heights, the GPS height only past them")
    func points() throws {
        let activity = run(on: today)
        let course = try #require(CourseFromActivity.course(
            named: "Loop", routes: [route(of: activity, count: 4)], elevation: activity.elevationSamples, now: today))
        #expect(course.name == "Loop")
        #expect(course.source == .gpx)
        #expect(course.modifiedAt == today)
        #expect(course.points.map(\.latitude) == route(of: activity, count: 4).points.map(\.latitude))
        // Seconds 0, 10, 20 lie within the samples; 30 lies past them.
        #expect(course.points.map(\.altitude) == [10, 20, 30, 99])
    }

    @Test("the parts of a joined activity in their order; fewer than two places is no course")
    func parts() throws {
        let activity = run(on: today)
        let later = route(of: activity, count: 2, from: 100), earlier = route(of: activity, count: 2)
        let course = try #require(CourseFromActivity.course(named: "Joined", routes: [later, earlier], elevation: nil, now: today))
        #expect(course.points.count == 4)
        #expect(course.points.map(\.altitude) == [99, 99, 99, 99])
        #expect(CourseFromActivity.course(named: "One", routes: [route(of: activity, count: 1)], elevation: nil, now: today) == nil)
        #expect(CourseFromActivity.course(named: "None", routes: [], elevation: nil, now: today) == nil)
    }

    @Test("a height between two samples lies on the line between them")
    func height() {
        let samples = [ElevationSample(time: today, meters: 0), ElevationSample(time: today.addingTimeInterval(4), meters: 8)]
        #expect(CourseFromActivity.height(at: today.addingTimeInterval(1), in: samples) == 2)
        #expect(CourseFromActivity.height(at: today.addingTimeInterval(4), in: samples) == 8)
        #expect(CourseFromActivity.height(at: today.addingTimeInterval(-1), in: samples) == nil)
        #expect(CourseFromActivity.height(at: today, in: []) == nil)
    }

    // MARK: The iPhone

    @Test("Save as Course adds it under the activity's name and says so; without a route it says why")
    func save() async throws {
        let store = InMemoryStore()
        let model = TrainingModel(stores: stores(store), athlete: .fixture(timeZoneIdentifier: "UTC"))
        let withRoute = run(on: day(-1)), without = run(on: day(-2))
        try await store.upsert([withRoute, without])
        try await store.saveRoute(route(of: withRoute))
        let courses = CoursesViewModel(model: model)

        let course = try #require(await courses.saveCourse(from: withRoute, named: "Morning Run", asOf: today))
        #expect(courses.savedCourse?.name == "Morning Run")
        #expect(model.courses.map(\.id) == [course.id])

        courses.savedCourse = nil
        #expect(await courses.saveCourse(from: without, named: "Indoors", asOf: today) == nil)
        #expect(courses.savedCourse == nil)
        #expect(courses.errorMessage == CoursesViewModel.fromActivityErrorText(CoursesViewModel.FromActivityError.noRoute))
    }

    @Test("the activities to pick from have a route, are of the last year, newest first, named as shown")
    func choices() async throws {
        let store = InMemoryStore()
        let model = TrainingModel(stores: stores(store), athlete: .fixture(timeZoneIdentifier: "UTC"))
        try await store.upsert([steady])
        try await model.load(in: day(-30)...day(1), asOf: today)
        // Planned the day before it was run.
        let plan = PlannedActivity(workoutID: steady.id, date: day(-4))
        let planned = run(on: day(-3), linkedTo: plan.id)
        let named = run(on: day(-1), title: "Park Loop")
        let indoor = run(on: day(-2))
        let old = run(on: day(-400))
        try await store.upsert([plan])
        try await store.upsert([planned, named, indoor, old])
        for activity in [planned, named, old] { try await store.saveRoute(route(of: activity)) }

        let choices = await CoursesViewModel(model: model).routeChoices(asOf: today)
        #expect(choices.map(\.id) == [named.id, planned.id])
        #expect(choices.map(\.title) == ["Park Loop", "Steady"])
    }

    // MARK: The Mac

    private func calendar(with store: InMemoryStore) async throws -> MonthCalendarViewModel {
        try await store.upsert([steady])
        let model = TrainingModel(stores: stores(store), athlete: .fixture(timeZoneIdentifier: "UTC"))
        let viewModel = MonthCalendarViewModel(model: model, today: today)
        await viewModel.load(asOf: today)
        return viewModel
    }

    @Test("on the Mac Save as Course selects the course")
    func macSave() async throws {
        let store = InMemoryStore()
        let activity = run(on: day(-1))
        try await store.upsert([activity])
        try await store.saveRoute(route(of: activity))
        let viewModel = try await calendar(with: store)

        #expect(await viewModel.saveCourse(fromActivityID: activity.id, named: "Running", asOf: today))
        #expect(viewModel.selectedCourse?.name == "Running")
        #expect(viewModel.courses.savedCourse == nil)
    }

    @Test("a copy of a done workout asks whether its route becomes the copy's course; yes gives it the course")
    func copyAsks() async throws {
        let store = InMemoryStore()
        let done = PlannedActivity(workoutID: steady.id, date: day(-2))
        let activity = run(on: day(-2), linkedTo: done.id)
        var linked = done
        linked.completedActivityID = activity.id
        try await store.upsert([linked])
        try await store.upsert([activity])
        try await store.saveRoute(route(of: activity))
        let viewModel = try await calendar(with: store)

        #expect(await viewModel.copy(planID: done.id, to: day(3), asOf: today))
        let question = try #require(viewModel.routeCourseQuestion)
        #expect(question.activityID == activity.id)
        #expect(question.title == "Steady")

        #expect(await viewModel.useRouteAsCourse(asOf: today))
        #expect(viewModel.routeCourseQuestion == nil)
        let copy = try #require(try await store.plan(id: question.planID))
        let courseID = try #require(copy.courseID)
        #expect(viewModel.courses.courses.map(\.id) == [courseID])
        #expect(viewModel.courses.courses.first?.name == "Steady")
    }

    @Test("no question for a done workout without a route, or a copy that keeps a course")
    func copyDoesntAsk() async throws {
        let store = InMemoryStore()
        let course = try #require(CourseFromActivity.course(
            named: "Own", routes: [route(of: run(on: today))], elevation: nil, now: today))
        try await store.saveCourse(course)
        let indoors = PlannedActivity(workoutID: steady.id, date: day(-2))
        let indoorRun = run(on: day(-2), linkedTo: indoors.id)
        var indoorsDone = indoors
        indoorsDone.completedActivityID = indoorRun.id
        let withCourse = PlannedActivity(workoutID: steady.id, date: day(-3), courseID: course.id)
        let courseRun = run(on: day(-3), linkedTo: withCourse.id)
        var withCourseDone = withCourse
        withCourseDone.completedActivityID = courseRun.id
        try await store.upsert([indoorsDone, withCourseDone])
        try await store.upsert([indoorRun, courseRun])
        try await store.saveRoute(route(of: courseRun))
        let viewModel = try await calendar(with: store)

        #expect(await viewModel.copy(planID: indoors.id, to: day(3), asOf: today))
        #expect(viewModel.routeCourseQuestion == nil)
        #expect(await viewModel.copy(planID: withCourse.id, to: day(4), asOf: today))
        #expect(viewModel.routeCourseQuestion == nil)
    }

    @Test("a copy undone while the question is up gets no course, and none is made")
    func undoneCopy() async throws {
        let store = InMemoryStore()
        let done = PlannedActivity(workoutID: steady.id, date: day(-2))
        let activity = run(on: day(-2), linkedTo: done.id)
        var linked = done
        linked.completedActivityID = activity.id
        try await store.upsert([linked])
        try await store.upsert([activity])
        try await store.saveRoute(route(of: activity))
        let viewModel = try await calendar(with: store)
        #expect(await viewModel.copy(planID: done.id, to: day(3), asOf: today))
        let question = try #require(viewModel.routeCourseQuestion)

        try await store.deletePlan(id: question.planID)

        #expect(!(await viewModel.useRouteAsCourse(asOf: today)))
        #expect(viewModel.courses.courses.isEmpty)
    }
}
