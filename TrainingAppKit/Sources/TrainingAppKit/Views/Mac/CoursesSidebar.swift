#if os(macOS)
import SwiftUI
import TrainingCore

/// The Courses side of the library panel (IOS-159): the athlete's courses by name with their length. A click shows one
/// in the inspector; GPX files dropped here are added, as with the panel's add button.
struct CoursesSidebar: View {
    let viewModel: MonthCalendarViewModel
    @Environment(\.mainContent) private var mainContent
    @State private var query = ""
    @State private var isDropTargeted = false

    var body: some View {
        // Read once: each read filters the list.
        let courses = viewModel.courses(matching: query)
        VStack(spacing: 0) {
            MacSearchField(prompt: "Search Courses", text: $query)
                .padding(8)
            if viewModel.courses.courses.isEmpty {
                ContentUnavailableView {
                    Label("No Courses", systemImage: MoreRoute.courses.systemImage)
                } description: {
                    Text("Add a GPX file with the + button, or drop one here, then give it to a planned workout or a race.")
                }
                .frame(maxHeight: .infinity)
            } else if courses.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(courses) { row($0) }
                    }
                    .padding(.horizontal, 8)
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = MonthCalendarViewModel.gpxFiles(in: urls)
            guard !files.isEmpty else { return false }
            Task { await viewModel.importCourses(from: files) }
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.accentColor, lineWidth: 2)
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Shows the course's details, and the course itself on the map.
    private func open(_ course: CourseSummary) {
        viewModel.select(courseID: course.id)
        mainContent?.show(courseID: course.id)
    }

    private func row(_ course: CourseSummary) -> some View {
        let isSelected = viewModel.selectedCourseID == course.id
        return VStack(alignment: .leading, spacing: 2) {
            Text(course.name).lineLimit(1)
            Text(viewModel.courses.detailText(course))
                .appFont(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onTapGesture { open(course) }
        .contextMenu {
            Button("Show Details") { viewModel.select(courseID: course.id) }
            Button("Rename…") {
                viewModel.select(courseID: course.id)
                viewModel.newItemID = course.id
            }
            Divider()
            Button("Delete…", role: .destructive) { viewModel.askToDelete(courseID: course.id) }
        }
        .help(course.name)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { open(course) }
        // While a course is changed on the map, no other is opened, renamed or deleted from here.
        .disabled(mainContent?.isEditingCourse == true)
    }
}
#endif
