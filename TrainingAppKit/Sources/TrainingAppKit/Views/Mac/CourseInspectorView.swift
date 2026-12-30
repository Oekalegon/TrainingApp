#if os(macOS)
import SwiftUI
import TrainingCore

/// The inspector on a course (IOS-159): its name, saved on Return or leaving the field, its elevation profile and
/// climbs, and Delete. The course itself is on the main map, where it is changed too; what is picked here shows there.
struct CourseInspectorView: View {
    let viewModel: MonthCalendarViewModel
    let course: CourseSummary
    @Environment(\.activityRouteSource) private var routeSource
    @Environment(\.mainContent) private var mainContent
    @State private var courseViewModel: CourseViewModel?
    @State private var name = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Label(course.name, systemImage: MoreRoute.courses.systemImage).appFont(.headline)
                TextField("Name", text: $name)
                    .focused($isNameFocused)
                    .onSubmit { save() }
                if let loaded = courseViewModel?.course {
                    LabeledContent(
                        "Distance",
                        value: ActivityDistanceTrack.axisText(meters: loaded.distanceMeters, in: .deviceDefault))
                }
            }
            .padding()
            Divider()
            if let elevation = courseViewModel?.elevation {
                CourseElevationDetailScreen(elevation: elevation, routeMap: nil)
                    .environment(\.isInWorkoutInfoPanel, true)
                    .environment(\.workoutPanelHighlight, mainContent?.courseHighlight)
                    // Another course starts with nothing picked.
                    .id(courseViewModel?.courseID)
                // A drawn course's heights are the elevation model's (IOS-163), whose licence asks for the credit.
                if courseViewModel?.course?.source == .drawn {
                    Text(CourseHeightsCredit.text).appFont(.caption2).foregroundStyle(.secondary).padding(.horizontal)
                }
            } else {
                Text(courseViewModel?.noElevationText ?? "")
                    .foregroundStyle(.secondary)
                    .padding()
                Spacer(minLength: 0)
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Button("Delete Course…", role: .destructive) { viewModel.askToDelete(courseID: course.id) }
                    // Not under the hands that change it: what isn't saved would go with it.
                    .disabled(mainContent?.isEditing(courseID: course.id) == true)
                Text("A deleted course comes off the planned workouts, races and workout templates that have it.")
                    .appFont(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        // The map follows the course in the panel, however it was selected.
        .onAppear { mainContent?.panelShows(courseID: course.id) }
        .onDisappear { mainContent?.panelClosed(courseID: course.id) }
        // A climb picked shows on the map, also after the map was switched to something else.
        .onChange(of: mainContent?.courseHighlight.span) { _, span in
            if span != nil, mainContent?.kind == .map { mainContent?.show(courseID: course.id) }
        }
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
