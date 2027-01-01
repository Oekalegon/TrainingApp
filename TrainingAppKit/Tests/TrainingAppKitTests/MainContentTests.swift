#if os(macOS)
import Foundation
import GeoCore
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("MainContent")
struct MainContentTests {
    private let first = UUID(), second = UUID()

    private func shownCourse(_ main: MainContent) -> UUID? {
        guard case .course(let id) = main.shown else { return nil }
        return id
    }

    @Test("the map follows the course in the panel, and keeps what is then picked on it")
    func followsPanel() {
        let main = MainContent()
        main.show(courseID: first)
        main.courseHighlight.span = 0...100
        // As after Show Details, an import or Save as Course.
        main.panelShows(courseID: second)
        #expect(shownCourse(main) == second && main.courseHighlight.span == nil)
        main.courseHighlight.span = 200...300
        main.show(courseID: second)
        #expect(main.courseHighlight.span == 200...300)
    }

    @Test("a course in the panel leaves the plan up")
    func planStays() {
        let main = MainContent()
        main.panelShows(courseID: first)
        #expect(main.kind == .plan)
    }

    private func courses() -> CoursesViewModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store,
            athleteStore: store, trainingPlanStore: store, courseStore: store)
        return CoursesViewModel(model: TrainingModel(stores: stores, athlete: .fixture(timeZoneIdentifier: "UTC")))
    }

    private func isDrawing(_ main: MainContent) -> Bool {
        guard case .drawing(let draft) = main.shown else { return false }
        return draft === main.draft
    }

    private let line = Course(
        name: "Loop", points: [CoursePoint(latitude: 47, longitude: 9), CoursePoint(latitude: 47.01, longitude: 9)],
        source: .gpx)

    @Test("a new or changed course is drawn on the map, and stays while the panel changes under it")
    func drawing() {
        let main = MainContent()
        main.startNewCourse(courses: courses(), heights: nil)
        main.panelShows(courseID: second)
        main.panelShowsNoRoute()
        main.choose(.map)
        #expect(main.kind == .map && isDrawing(main) && main.draft?.isNew == true)
        main.edit(line, courses: courses(), heights: nil)
        #expect(isDrawing(main) && main.draft?.courseID == line.id && main.draft?.isNew == false)
    }

    @Test("a second new course doesn't take the name of one still being saved, and Escape keeps a line being routed")
    func quickDrawings() async {
        let main = MainContent()
        let courses = courses()
        main.startNewCourse(courses: courses, heights: nil)
        let first = main.draft
        first?.drawing.add(Coordinate(latitude: 47, longitude: 9))
        first?.drawing.add(Coordinate(latitude: 47.01, longitude: 9))
        main.startNewCourse(courses: courses, heights: nil)
        #expect(main.draft?.name == "New Course 2")
        let second = main.draft
        second?.drawing.add(Coordinate(latitude: 47, longitude: 9))
        second?.drawing.add(Coordinate(latitude: 47.02, longitude: 9))
        main.finishDrawing()
        await second?.finish()
        await first?.finish()
        #expect(courses.courses.map(\.name).sorted() == ["New Course 1", "New Course 2"])
    }

    @Test("going to the plan or opening a course finishes the drawing")
    func drawingEnded() {
        let main = MainContent()
        main.startNewCourse(courses: courses(), heights: nil)
        main.choose(.plan)
        #expect(main.draft == nil && main.kind == .plan)
        main.edit(line, courses: courses(), heights: nil)
        main.show(courseID: first)
        #expect(main.draft == nil && shownCourse(main) == first)
    }
}
#endif
