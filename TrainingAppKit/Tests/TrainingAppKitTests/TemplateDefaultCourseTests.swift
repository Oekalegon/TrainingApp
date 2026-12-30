import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Template default course")
@MainActor
struct TemplateDefaultCourseTests {
    private let today = Date(timeIntervalSince1970: 1_700_000_000)
    private let template = BuiltInWorkoutTemplates.climbTimeTrial

    private func makeModel() async throws -> (InMemoryStore, TrainingModel, UUID) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, courseStore: store
        )
        let model = TrainingModel(stores: stores, athlete: .fixture())
        let points = [CoursePoint(latitude: 60, longitude: 11), CoursePoint(latitude: 60.01, longitude: 11)]
        let course = try await model.save(Course(name: "Hill", points: points, source: .gpx))
        return (store, model, course.id)
    }

    @Test("the planned-workout sheet offers the template's default, and none saves as none despite it")
    func sheet() async throws {
        let (store, model, courseID) = try await makeModel()
        try await model.setDefaultCourse(courseID, forTemplate: template.id)
        let sheet = PlannedWorkoutSheetViewModel(model: model, date: today, templates: [template], scheduler: nil)
        sheet.selectedTemplate = template

        #expect(sheet.inheritedCourse == InheritedCourse(courseID: courseID, source: .template))

        sheet.courseID = PlannedActivity.noCourseID
        #expect(await sheet.save(asOf: today))
        let plan = try #require(model.plans.first)
        #expect(model.courseID(for: plan) == nil)
        #expect(try await MacStores.courseUses(in: store, asOf: today).isEmpty)
    }

    @Test("editing a plan inherits its template's default also when the sheet doesn't offer the template")
    func editingWithoutTheTemplate() async throws {
        let (_, model, courseID) = try await makeModel()
        try await model.setDefaultCourse(courseID, forTemplate: template.id)
        let workout = try template.instantiate()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: today)
        try await model.add(plan)

        let sheet = PlannedWorkoutSheetViewModel(model: model, editing: plan, templates: [], scheduler: nil)

        #expect(sheet.inheritedCourse == InheritedCourse(courseID: courseID, source: .template))
        #expect(!sheet.hasUnsavedChanges)
    }

    @Test("a coming plan on its template's default counts as a use of the course")
    func uses() async throws {
        let (store, model, courseID) = try await makeModel()
        try await model.setDefaultCourse(courseID, forTemplate: template.id)
        let workout = try template.instantiate()
        try await model.add(workout)
        try await model.add(PlannedActivity(workoutID: workout.id, date: today))

        #expect(try await MacStores.courseUses(in: store, asOf: today)[courseID] != nil)
    }

    @Test("a plan takes its race day's course from the races given, loaded or not")
    func raceOutsideTheWindow() async throws {
        let (_, model, courseID) = try await makeModel()
        var race = Race(name: "Race", date: today, priority: .primary, distanceMeters: 5000)
        race.courseID = courseID
        let plan = PlannedActivity(workoutID: UUID(), date: today)

        #expect(model.courseID(for: plan, among: [race], calendar: .current) == courseID)
    }

    @Test("the library sets and takes off a template's default course")
    func library() async throws {
        let (_, model, courseID) = try await makeModel()
        let library = WorkoutLibraryViewModel(model: model)

        await library.setDefaultCourse(courseID, forTemplate: template.id)
        #expect(library.defaultCourseID(ofTemplate: template.id) == courseID)

        await library.setDefaultCourse(nil, forTemplate: template.id)
        #expect(library.defaultCourseID(ofTemplate: template.id) == nil)
        #expect(library.defaultCourseError == nil)
    }
}
