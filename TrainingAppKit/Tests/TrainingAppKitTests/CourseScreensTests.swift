import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Courses on the iPhone (IOS-158)")
struct CourseScreensTests {
    private func day(_ offset: Int) -> Date {
        Date(timeIntervalSince1970: 1_700_000_000 + Double(offset) * 86400)
    }

    private func makeModel() async throws -> (InMemoryStore, TrainingModel) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, courseStore: store
        )
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        try await store.save(athlete)
        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(-7)...day(30), asOf: day(0))
        return (store, model)
    }

    /// A GPX file in a folder of its own, named `fileName`.
    private func gpxFile(_ fileName: String = "Hill Loop.gpx", withHeights: Bool = true) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let points = (0..<5).map { index in
            let ele = withHeights ? "<ele>\(100 + index * 10)</ele>" : ""
            return #"<trkpt lat="\#(47 + Double(index) * 0.001)" lon="9.5">\#(ele)</trkpt>"#
        }.joined()
        let text = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1"><trk><trkseg>\(points)</trkseg></trk></gpx>
        """
        let url = folder.appendingPathComponent(fileName)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func course(_ name: String = "Loop") -> Course {
        Course(
            name: name,
            points: [CoursePoint(latitude: 47, longitude: 9, altitude: 10), CoursePoint(latitude: 47.01, longitude: 9, altitude: 20)],
            source: .gpx)
    }

    // MARK: The list

    @Test("a GPX file is added, named after the file, and listed with its length; a bad file says why")
    func importCourse() async throws {
        let (_, model) = try await makeModel()
        let viewModel = CoursesViewModel(model: model, system: .metric)
        let added = try #require(await viewModel.importCourse(from: try gpxFile(), asOf: day(0)))
        #expect(added.name == "Hill Loop")
        #expect(viewModel.courses.map(\.id) == [added.id])
        #expect(viewModel.distanceText(viewModel.courses[0]) == ActivityDistanceTrack.axisText(meters: viewModel.courses[0].distanceMeters, in: .metric))
        #expect(viewModel.distanceText(viewModel.courses[0]).hasSuffix(" m"))
        #expect(viewModel.detailText(viewModel.courses[0]) == viewModel.distanceText(viewModel.courses[0]))

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bad = folder.appendingPathComponent("empty.gpx")
        try Data("<gpx></gpx>".utf8).write(to: bad)
        #expect(await viewModel.importCourse(from: bad) == nil)
        #expect(viewModel.errorMessage == CourseGPXReader.ReadError.noLine.errorDescription)
        #expect(viewModel.courses.count == 1)
    }

    @Test("renaming and deleting go through the model; a deleted course comes off its plans")
    func renameAndDelete() async throws {
        let (store, model) = try await makeModel()
        let viewModel = CoursesViewModel(model: model)
        let saved = try await model.save(course())
        let plan = PlannedActivity(workoutID: UUID(), date: day(2), courseID: saved.id)
        try await store.upsert([plan])

        #expect(await viewModel.rename(viewModel.courses[0], to: "Lake"))
        #expect(viewModel.courses.map(\.name) == ["Lake"])
        #expect(await viewModel.delete(viewModel.courses[0]))
        #expect(viewModel.courses.isEmpty)
        #expect(try await store.plan(id: plan.id)?.courseID == nil)
    }

    // MARK: One course

    @Test("a course is read with its elevation and map; one without heights says so; a missing one is missing")
    func courseViewModel() async throws {
        let (_, model) = try await makeModel()
        let saved = try await model.save(course())
        var mapsMade = 0
        let viewModel = CourseViewModel(courseID: saved.id, model: model) { _ in
            mapsMade += 1
            return nil
        }
        #expect(viewModel.state == .loading)
        #expect(viewModel.name == "Loop")
        await viewModel.load()
        #expect(viewModel.state == .loaded)
        #expect(viewModel.elevation != nil)
        #expect(viewModel.noElevationText == nil)
        #expect(mapsMade == 1)

        // A rename keeps the elevation and the map.
        try await model.renameCourse(id: saved.id, to: "Lake")
        await viewModel.load()
        #expect(viewModel.name == "Lake")
        #expect(mapsMade == 1)

        var flat = course("Flat")
        flat.points = flat.points.map { CoursePoint(latitude: $0.latitude, longitude: $0.longitude) }
        let noHeights = try await model.save(flat)
        let flatViewModel = CourseViewModel(courseID: noHeights.id, model: model)
        await flatViewModel.load()
        #expect(flatViewModel.elevation == nil)
        #expect(flatViewModel.noElevationText != nil)

        let missing = CourseViewModel(courseID: UUID(), model: model)
        await missing.load()
        #expect(missing.state == .missing)
        #expect(missing.name == TrainingModel.untitledCourseName)
    }

    // MARK: Forms

    @Test("a new planned workout keeps the course chosen, and an edit changes only the course")
    func plannedWorkoutCourse() async throws {
        let (_, model) = try await makeModel()
        let saved = try await model.save(course())
        let sheet = PlannedWorkoutSheetViewModel(model: model, date: day(2), scheduler: nil)
        sheet.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        #expect(sheet.courses.map(\.id) == [saved.id])
        sheet.courseID = saved.id
        #expect(await sheet.save(asOf: day(0)))
        let plan = try #require(model.plans.first)
        #expect(plan.courseID == saved.id)

        let editor = PlannedWorkoutSheetViewModel(model: model, editing: plan, scheduler: nil)
        #expect(editor.courseID == saved.id)
        #expect(!editor.hasUnsavedChanges)
        editor.courseID = nil
        #expect(editor.hasUnsavedChanges)
        #expect(await editor.save(asOf: day(0)))
        let edited = try #require(model.plans.first { $0.id == plan.id })
        #expect(edited.courseID == nil)
        #expect(edited.workoutID == plan.workoutID)
        #expect(edited.date == plan.date)
    }

    @Test("a course added from a form's GPX file is chosen; a bad file sets the form's own error")
    func formImport() async throws {
        let (_, model) = try await makeModel()
        let sheet = PlannedWorkoutSheetViewModel(model: model, date: day(2), scheduler: nil)
        await sheet.importCourse(from: try gpxFile("Track.gpx"), asOf: day(0))
        #expect(sheet.courseID == model.courses.first?.id)
        #expect(sheet.courseImportError == nil)
        #expect(sheet.saveError == nil)

        let race = RaceSheetViewModel(model: model, date: day(10))
        await race.importCourse(from: FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID()).gpx"))
        #expect(race.courseID == nil)
        #expect(race.courseImportError != nil)
        #expect(race.saveError == nil)
    }

    @Test("a race keeps its course, and the race-day workout shows it in its view")
    func raceCourse() async throws {
        let (_, model) = try await makeModel()
        let saved = try await model.save(course())
        let race = RaceSheetViewModel(model: model, date: day(10))
        race.name = "10K"
        race.distancePreset = .tenK
        race.courseID = saved.id
        #expect(await race.save())
        #expect(model.races.first?.courseID == saved.id)

        let sheet = PlannedWorkoutSheetViewModel(model: model, date: day(10), scheduler: nil)
        sheet.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        #expect(await sheet.save(asOf: day(0)))
        let plan = try #require(model.plans.first)
        #expect(plan.courseID == nil)
        let detail = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil)
        #expect(detail.courseID == saved.id)
    }

    @Test("a plan's own course wins over the race's on its day; a blank rename changes nothing")
    func ownCourseFirst() async throws {
        let (_, model) = try await makeModel()
        let raceCourse = try await model.save(course())
        let own = try await model.save(course())
        let race = RaceSheetViewModel(model: model, date: day(10))
        race.name = "10K"
        race.distancePreset = .tenK
        race.courseID = raceCourse.id
        #expect(await race.save())
        let sheet = PlannedWorkoutSheetViewModel(model: model, date: day(10), scheduler: nil)
        sheet.selectedTemplate = BuiltInWorkoutTemplates.recoveryRun
        sheet.courseID = own.id
        #expect(await sheet.save(asOf: day(0)))
        let plan = try #require(model.plans.first)
        #expect(PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil).courseID == own.id)

        let courses = CoursesViewModel(model: model)
        let summary = try #require(model.courses.first { $0.id == own.id })
        #expect(await courses.rename(summary, to: "  ") == false)
        #expect(model.courses.first { $0.id == own.id }?.name == summary.name)
    }
}
