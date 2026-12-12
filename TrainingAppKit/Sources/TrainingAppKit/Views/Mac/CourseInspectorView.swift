#if os(macOS)
import SwiftUI
import TrainingCore

/// The inspector on a course (IOS-159): its name, saved on Return or leaving the field, its map and Elevation cards,
/// which open larger in a sheet, and Delete.
struct CourseInspectorView: View {
    let viewModel: MonthCalendarViewModel
    let course: CourseSummary
    @Environment(\.activityRouteSource) private var routeSource
    @State private var courseViewModel: CourseViewModel?
    @State private var destination: CourseCardDestination?
    @State private var name = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        Form {
            Section {
                Label(course.name, systemImage: MoreRoute.courses.systemImage).font(.headline)
                TextField("Name", text: $name)
                    .focused($isNameFocused)
                    .onSubmit { save() }
            }
            if let courseViewModel {
                CourseCardsSection(viewModel: courseViewModel, destination: $destination, showsName: false)
            }
            Section {
                Button("Delete Course…", role: .destructive) { viewModel.askToDelete(courseID: course.id) }
            } footer: {
                Text("A deleted course comes off the planned workouts and races that have it.")
            }
        }
        .formStyle(.grouped)
        .courseCardDestinations($destination, viewModel: courseViewModel)
        // Again after a rename: the map and elevation stay, as the points haven't changed.
        .task(id: course) {
            courseViewModel = await CourseViewModel.loaded(
                courseViewModel, courseID: course.id, model: viewModel.model,
                makeMap: ActivityRouteSource.courseMapMaker(routeSource))
        }
        // Renamed elsewhere: the field shows what is stored.
        .onChange(of: course.name, initial: true) { _, stored in name = stored }
        .onChange(of: isNameFocused) { if !isNameFocused { save() } }
        .onChange(of: viewModel.newItemID, initial: true) { _, id in
            if id == course.id {
                isNameFocused = true
                viewModel.newItemID = nil
            }
        }
        // A name still being typed when something else is clicked.
        .onDisappear { save() }
    }

    private func save() {
        guard CoursesViewModel.isValidName(name) else {
            name = course.name
            return
        }
        let new = name
        Task { await viewModel.rename(courseID: course.id, to: new) }
    }
}
#endif
