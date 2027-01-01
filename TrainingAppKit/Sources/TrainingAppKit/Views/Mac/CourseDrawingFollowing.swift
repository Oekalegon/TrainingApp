#if os(macOS)
import SwiftUI

/// Keeps the window in step with the course being drawn or changed (APP-84): the inspector comes up with it, it is
/// selected in the Courses side once saved, selecting anything else finishes it, and deleting it ends the drawing.
struct CourseDrawingFollowing: ViewModifier {
    let viewModel: MonthCalendarViewModel
    let main: MainContent
    @Binding var showsInspector: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: main.draft?.courseID) { _, id in
                if id != nil { showsInspector = true }
            }
            .onChange(of: main.draft?.isSaved) { _, isSaved in
                // Only the mark in the list: a select would move the keyboard from the name being typed.
                if isSaved == true, let draft = main.draft { viewModel.selectedCourseID = draft.courseID }
            }
            .onChange(of: viewModel.selectionID) { _, id in
                if let id, id != main.draft?.courseID { main.endDrawing() }
            }
            .onChange(of: viewModel.planningDay) { _, day in
                if day != nil { main.endDrawing() }
            }
            .onChange(of: viewModel.courses.courses.map(\.id)) { _, ids in
                if let draft = main.draft, draft.isSaved, !ids.contains(draft.courseID) { main.discardDrawing() }
            }
    }
}
#endif
