import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Test segments in the app")
@MainActor
struct TestSegmentViewModelTests {
    private let today = Date(timeIntervalSince1970: 1_700_000_000)
    private let template = BuiltInWorkoutTemplates.climbTimeTrial

    /// A model with a climb of about 2.2 km, another road elsewhere and a segment cut from the climb.
    private func makeModel() async throws -> (TrainingModel, climb: UUID, other: UUID, segment: UUID) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, courseStore: store
        )
        let model = TrainingModel(stores: stores, athlete: .fixture())
        func line(_ latitude: Double) -> [CoursePoint] {
            (0...20).map { CoursePoint(latitude: latitude + Double($0) * 0.001, longitude: 11) }
        }
        let climb = try await model.save(Course(name: "Hill", points: line(60), source: .gpx))
        let other = try await model.save(Course(name: "Road", points: line(61), source: .gpx))
        let segment = try await model.makeTestSegment(from: climb.id, start: 200, end: 1500)
        return (model, climb.id, other.id, segment.id)
    }

    private func sheet(_ model: TrainingModel) -> PlannedWorkoutSheetViewModel {
        let sheet = PlannedWorkoutSheetViewModel(model: model, date: today, templates: [template], scheduler: nil)
        sheet.selectedTemplate = template
        return sheet
    }

    @Test("a new plan follows the template's segment, and saves its own when chosen")
    func save() async throws {
        let (model, climb, _, segment) = try await makeModel()
        try await model.setDefaultTestSegment(segment, forTemplate: template.id)
        let form = sheet(model)

        #expect(form.showsTestSegment)
        #expect(form.inheritedTestSegmentID == segment)

        form.chooseTestSegment(climb)
        #expect(await form.save(asOf: today))
        #expect(model.plans.first?.testSegmentID == climb)
    }

    @Test("a course without the plan's own segment isn't chosen")
    func refused() async throws {
        let (model, climb, other, segment) = try await makeModel()
        let form = sheet(model)
        form.chooseTestSegment(segment)

        #expect(await form.chooseCourse(other) == false)
        #expect(form.courseID == nil)
        #expect(form.courseImportError == TestSegmentText.courseRefused)
        #expect(await form.chooseCourse(climb))
        #expect(form.courseID == climb)
    }

    @Test("a segment only followed from the template doesn't stop a course, but is warned about")
    func inheritedWarns() async throws {
        let (model, climb, other, segment) = try await makeModel()
        try await model.setDefaultTestSegment(segment, forTemplate: template.id)
        let form = sheet(model)

        #expect(await form.chooseCourse(other))
        #expect(await TestSegmentText.warning(segmentID: segment, courseID: other, model: model) != nil)
        #expect(await TestSegmentText.warning(segmentID: segment, courseID: climb, model: model) == nil)
    }

    @Test("changing only the segment is an unsaved change, and saving keeps it")
    func edit() async throws {
        let (model, _, _, segment) = try await makeModel()
        let workout = try template.instantiate()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: today)
        try await model.add(plan)
        let form = PlannedWorkoutSheetViewModel(model: model, editing: plan, templates: [template], scheduler: nil)
        #expect(!form.hasUnsavedChanges)

        form.chooseTestSegment(segment)
        #expect(form.hasUnsavedChanges)
        #expect(await form.save(asOf: today))
        #expect(model.plans.first?.testSegmentID == segment)
    }

    @Test("the library says why a default course without the segment is refused")
    func library() async throws {
        let (model, climb, other, segment) = try await makeModel()
        let library = WorkoutLibraryViewModel(model: model)
        #expect(library.showsTestSegment(ofTemplate: template.id))

        await library.setDefaultTestSegment(segment, forTemplate: template.id)
        await library.setDefaultCourse(other, forTemplate: template.id)
        #expect(library.defaultCourseID(ofTemplate: template.id) == nil)
        #expect(library.defaultCourseError == TestSegmentText.courseRefused)

        await library.setDefaultCourse(climb, forTemplate: template.id)
        #expect(library.defaultCourseID(ofTemplate: template.id) == climb)
        #expect(!library.showsTestSegment(ofTemplate: BuiltInWorkoutTemplates.easyRun.id))
    }

    @Test("cutting keeps the segment at least 100 m long and hands over the saved course")
    func cut() async throws {
        let (model, climb, _, _) = try await makeModel()
        var chosen: UUID?
        let cut = SegmentCutViewModel(courseID: climb, model: model) { chosen = $0 }
        await cut.load()

        cut.setEnd(1000)
        cut.setStart(5000)
        #expect(cut.start == 900)
        cut.setStart(300)
        cut.setEnd(0)
        #expect(cut.end == 400)

        #expect(await cut.save())
        let id = try #require(chosen)
        let saved = try #require(try await model.course(id: id))
        #expect(abs(saved.distanceMeters - 100) < 1)
        #expect(saved.name == "Hill – test segment")
    }
}
