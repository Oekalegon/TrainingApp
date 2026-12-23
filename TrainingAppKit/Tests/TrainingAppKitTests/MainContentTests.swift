#if os(macOS)
import Foundation
import Testing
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

    @Test("while a course is changed the map stays on it, and goes to the panel's course afterwards")
    func editing() {
        let main = MainContent()
        main.show(courseID: first)
        main.panelShows(courseID: first)
        main.isEditingCourse = true
        #expect(main.isEditing(courseID: first) && !main.isEditing(courseID: second))
        main.panelClosed(courseID: first)
        main.panelShows(courseID: second)
        #expect(shownCourse(main) == first)
        main.isEditingCourse = false
        #expect(shownCourse(main) == second && !main.isEditing(courseID: first))
    }

    @Test("after a change, a panel that no longer shows a course leaves the map where it was")
    func editingPanelClosed() {
        let main = MainContent()
        main.show(courseID: first)
        main.panelShows(courseID: first)
        main.isEditingCourse = true
        main.panelClosed(courseID: first)
        main.isEditingCourse = false
        #expect(shownCourse(main) == first)
    }
}
#endif
