import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Courses on the Mac (IOS-159)")
struct MacCourseTests {
    /// Tuesday 14 November 2023, 22:13 UTC.
    private let today = Date(timeIntervalSince1970: 1_700_000_000)

    private func day(_ offset: Int) -> Date {
        today.addingTimeInterval(Double(offset) * 86400)
    }

    private let steady = StructuredWorkout(
        name: "Steady", sport: .running,
        blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(3600), target: .heartRateZone(2))])]
    )

    private func makeViewModel(plans: [PlannedActivity] = []) async throws -> (InMemoryStore, MonthCalendarViewModel) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store,
            athleteStore: store, trainingPlanStore: store, courseStore: store
        )
        try await store.upsert([steady])
        try await store.upsert(plans)
        let model = TrainingModel(stores: stores, athlete: .fixture(timeZoneIdentifier: "UTC"))
        let viewModel = MonthCalendarViewModel(model: model, today: today)
        await viewModel.load(asOf: today)
        return (store, viewModel)
    }

    private func course(_ name: String = "Loop") -> Course {
        Course(
            name: name,
            points: [CoursePoint(latitude: 47, longitude: 9, altitude: 10), CoursePoint(latitude: 47.01, longitude: 9, altitude: 20)],
            source: .gpx)
    }

    /// A GPX file named `fileName` in a folder of its own.
    private func gpxFile(_ fileName: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let points = (0..<5).map { #"<trkpt lat="\#(47 + Double($0) * 0.001)" lon="9.5"><ele>100</ele></trkpt>"# }.joined()
        let text = #"<?xml version="1.0"?><gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1"><trk><trkseg>\#(points)</trkseg></trk></gpx>"#
        let url = folder.appendingPathComponent(fileName)
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test("dropped GPX files are added and the last one selected; a bad one says why and leaves the others")
    func importSeveral() async throws {
        let (_, viewModel) = try await makeViewModel()
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID()).gpx")
        let files = [try gpxFile("Alpha.gpx"), missing, try gpxFile("Beta.gpx")]
        #expect(MonthCalendarViewModel.gpxFiles(in: files + [URL(fileURLWithPath: "/tmp/notes.txt")]) == files)

        #expect(await viewModel.importCourses(from: files, asOf: today) == 2)
        #expect(viewModel.courses.courses.map(\.name).sorted() == ["Alpha", "Beta"])
        #expect(viewModel.selectedCourse?.name == "Beta")
        #expect(viewModel.courses.errorMessage != nil)
        #expect(viewModel.courses(matching: "alp").map(\.name) == ["Alpha"])
        #expect(viewModel.courses(matching: " ").count == 2)
    }

    @Test("a course is renamed, and a selected one deleted asks first, then comes off its plans and is let go")
    func renameAndDelete() async throws {
        let (store, viewModel) = try await makeViewModel()
        let saved = try await viewModel.model.save(course(), asOf: today)
        let planned = PlannedActivity(workoutID: steady.id, date: day(1), courseID: saved.id)
        try await store.upsert([planned])
        await viewModel.load(asOf: today)
        #expect(viewModel.courseID(ofPlanID: planned.id) == saved.id)

        #expect(await viewModel.rename(courseID: saved.id, to: "Lake", asOf: today))
        #expect(viewModel.courses.courses.map(\.name) == ["Lake"])
        #expect(await viewModel.rename(courseID: saved.id, to: "   ", asOf: today) == false)

        viewModel.select(courseID: saved.id)
        await viewModel.deleteSelected(asOf: today)
        let asked = try #require(viewModel.courseToDelete)
        #expect(asked.id == saved.id)
        #expect(viewModel.courses.courses.count == 1)
        #expect(await viewModel.deleteCourse(asked, asOf: today))
        #expect(viewModel.courses.courses.isEmpty)
        #expect(viewModel.selectedCourseID == nil)
        #expect(try await store.plan(id: planned.id)?.courseID == nil)
        #expect(viewModel.courseID(ofPlanID: planned.id) == nil)
    }

    @Test("a copied plan keeps its course; the race's course is edited in its draft and shown for its day")
    func copyAndRace() async throws {
        let (store, viewModel) = try await makeViewModel()
        let own = try await viewModel.model.save(course("Own"), asOf: today)
        let raceCourse = try await viewModel.model.save(course("Race"), asOf: today)
        let planned = PlannedActivity(workoutID: steady.id, date: day(1), courseID: own.id)
        try await store.upsert([planned])
        await viewModel.load(asOf: today)
        #expect(await viewModel.copy(planID: planned.id, to: day(3), asOf: today))
        let copies = try await store.plans(in: day(2)...day(4))
        #expect(copies.count == 1)
        #expect(copies.first?.courseID == own.id)

        let race = Race(name: "10K", date: viewModel.calendar.startOfDay(for: day(6)), priority: .primary, distanceMeters: 10_000)
        var draft = RaceDraft(race, calendar: viewModel.calendar, distanceSystem: .metric)
        #expect(draft.courseID == nil)
        draft.courseID = raceCourse.id
        let (applied, problems) = draft.applied(to: race, asOf: today)
        #expect(problems.isEmpty)
        #expect(applied.courseID == raceCourse.id)
        #expect(RaceDraft(applied, calendar: viewModel.calendar).courseID == raceCourse.id)

        try await viewModel.model.add(applied)
        let raceDay = PlannedActivity(workoutID: steady.id, date: day(6))
        try await store.upsert([raceDay])
        await viewModel.load(asOf: today)
        #expect(viewModel.courseID(ofPlanID: raceDay.id) == raceCourse.id)
    }

    @Test("the inspector's trail switch changes the race (TRN-59)")
    func trailDraft() async throws {
        let (_, viewModel) = try await makeViewModel()
        let race = Race(name: "Ridge", date: viewModel.calendar.startOfDay(for: day(6)), priority: .primary, distanceMeters: 30_000)
        var draft = RaceDraft(race, calendar: viewModel.calendar, distanceSystem: .metric)
        #expect(!draft.isTrail)
        draft.isTrail = true
        let (applied, problems) = draft.applied(to: race, asOf: today)
        #expect(problems.isEmpty && applied.isTrail)
        #expect(RaceDraft(applied, calendar: viewModel.calendar).isTrail)
    }

    @Test("a renamed course is named anew where it is shown")
    func renameShown() async throws {
        let (_, viewModel) = try await makeViewModel()
        let saved = try await viewModel.model.save(course("Loop"), asOf: today)
        let shown = CourseViewModel(courseID: saved.id, model: viewModel.model)
        await shown.load()
        #expect(await viewModel.rename(courseID: saved.id, to: "Lake", asOf: today))
        #expect(shown.name == "Lake")
    }
}
