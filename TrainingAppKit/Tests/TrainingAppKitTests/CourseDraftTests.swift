import Foundation
import GeoCore
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Drawing a course on the Mac (APP-84)")
struct CourseDraftTests {
    private func model() -> TrainingModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store,
            athleteStore: store, trainingPlanStore: store, courseStore: store)
        return TrainingModel(stores: stores, athlete: .fixture(timeZoneIdentifier: "UTC"))
    }

    private func add(_ latitude: Double, to draft: CourseDraft) async {
        draft.drawing.add(Coordinate(latitude: latitude, longitude: 9))
        await draft.drawing.settled()
        await draft.settled()
    }

    @Test("the names count up from the highest")
    func names() {
        #expect(CourseDraft.nextName(among: []) == "New Course 1")
        #expect(CourseDraft.nextName(among: ["New Course 4", "New Course 2", "Lake", "New Course x"]) == "New Course 5")
    }

    @Test("it is saved from its second point, and again at each change, as one course")
    func autosaves() async throws {
        let model = model()
        let draft = CourseDraft(courses: CoursesViewModel(model: model), heights: nil)
        await add(47, to: draft)
        #expect(!draft.isSaved && model.courses.isEmpty)
        await add(47.01, to: draft)
        await add(47.02, to: draft)
        #expect(draft.isSaved && model.courses.map(\.name) == ["New Course 1"])
        #expect(try await model.course(id: draft.courseID)?.points.count == 3)
        draft.drawing.undo()
        await draft.settled()
        #expect(try await model.course(id: draft.courseID)?.points.count == 2)
    }

    @Test("a name typed is stored, a blank one isn't, and a rename elsewhere holds")
    func renames() async throws {
        let model = model()
        let draft = CourseDraft(courses: CoursesViewModel(model: model), heights: nil)
        await add(47, to: draft)
        await add(47.01, to: draft)
        draft.name = "Lake"
        await draft.finish()
        #expect(model.courses.map(\.name) == ["Lake"])
        draft.name = "  "
        draft.rename()
        #expect(draft.name == "Lake")
        try await model.renameCourse(id: draft.courseID, to: "Hill", asOf: .now)
        await add(47.02, to: draft)
        #expect(model.courses.map(\.name) == ["Hill"] && draft.name == "Hill")
    }

    @Test("a deleted course isn't saved again")
    func staysDeleted() async throws {
        let model = model()
        let draft = CourseDraft(courses: CoursesViewModel(model: model), heights: nil)
        await add(47, to: draft)
        await add(47.01, to: draft)
        try await model.deleteCourse(id: draft.courseID, asOf: .now)
        await add(47.02, to: draft)
        await draft.finish()
        #expect(model.courses.isEmpty)
    }

    @Test("an existing course is written only once changed, and a rename keeps its line")
    func editing() async throws {
        let model = model()
        let original = try await model.save(
            Course(
                name: "Loop",
                points: [CoursePoint(latitude: 47, longitude: 9), CoursePoint(latitude: 47.001, longitude: 9)],
                source: .gpx),
            asOf: Date(timeIntervalSince1970: 0))
        let draft = CourseDraft(courses: CoursesViewModel(model: model), editing: original, heights: nil)
        #expect(draft.isSaved && draft.courseID == original.id)
        await draft.finish()
        #expect(try await model.course(id: original.id) == original)
        draft.name = "Lake"
        await draft.finish()
        #expect(try await model.course(id: original.id)?.points == original.points)
        await add(47.01, to: draft)
        let changed = try #require(try await model.course(id: original.id))
        #expect(changed.name == "Lake" && changed.source == .gpx && changed.points.count > original.points.count)
        #expect(model.courses.count == 1)
    }
}
