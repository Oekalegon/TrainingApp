import SwiftUI
import TrainingCore
import UniformTypeIdentifiers

/// More ▸ Courses (IOS-158): the athlete's courses by name with their length. The add button reads a GPX file, makes a
/// course of an activity (IOS-164) or draws one on the map (IOS-162); a tap opens the course with its map and elevation;
/// a swipe renames or deletes one.
struct CoursesView: View {
    @State var viewModel: CoursesViewModel
    @State private var isPicking = false
    /// "New Course from Activity…" is open (IOS-164).
    @State private var isPickingActivity = false
    /// A new course is being drawn (IOS-162).
    @State private var isDrawing = false
    /// The course just drawn, opened once the drawing has closed.
    @State private var drawnCourse: CourseSummary?
    /// The maps to draw on; `nil` on a device without maps, which can't draw.
    @Environment(\.activityRouteSource) private var routeSource
    @State private var selected: CourseSummary?
    @State private var renaming: CourseSummary?
    @State private var newName = ""
    @State private var deleting: CourseSummary?

    /// GPX files; plain XML too, as some apps save GPX without the type.
    static let gpxTypes = [UTType(filenameExtension: "gpx") ?? .xml, .xml]

    var body: some View {
        List {
            ForEach(viewModel.courses) { course in
                Button {
                    selected = course
                } label: {
                    LabeledContent {
                        Image(systemName: "chevron.right").appFont(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    } label: {
                        Text(course.name)
                        Text(viewModel.detailText(course))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .swipeActions {
                    // Red by tint, not by role: a destructive swipe button takes the row away before the alert is answered.
                    Button("Delete", systemImage: "trash") { deleting = course }
                        .tint(.red)
                    Button("Rename", systemImage: "pencil") {
                        newName = course.name
                        renaming = course
                    }
                }
            }
        }
        .overlay {
            if viewModel.courses.isEmpty {
                ContentUnavailableView {
                    Label("No Courses", systemImage: MoreRoute.courses.systemImage)
                } description: {
                    Text("Add a GPX file of a route you're going to run, then give it to a planned workout or a race.")
                } actions: {
                    Button("Add GPX File") { isPicking = true }
                        .disabled(viewModel.isImporting)
                    Button("New Course from Activity") { isPickingActivity = true }
                        .disabled(viewModel.isImporting)
                    if routeSource != nil {
                        Button("Draw a Course") { isDrawing = true }
                            .disabled(viewModel.isImporting)
                    }
                }
            }
        }
        .navigationTitle(MoreRoute.courses.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Add Course", systemImage: "plus") {
                    Button("Add GPX File…", systemImage: "doc") { isPicking = true }
                    Button("New Course from Activity…", systemImage: "figure.run") { isPickingActivity = true }
                    if routeSource != nil {
                        Button("Draw New Course…", systemImage: CourseDrawingPlan.systemImage) { isDrawing = true }
                    }
                }
                .disabled(viewModel.isImporting)
            }
        }
        // A drawn course (IOS-162), opened once it is saved.
        .courseDrawing(isPresented: $isDrawing, onDismiss: {
            if let drawnCourse { selected = drawnCourse }
            drawnCourse = nil
        }) {
            if let routeSource {
                CourseDrawingView(library: routeSource.library, courses: viewModel) { course in
                    drawnCourse = course?.summary
                    isDrawing = false
                }
            }
        }
        // A course of an activity's track (IOS-164), opened once it is made.
        .sheet(isPresented: $isPickingActivity) {
            ActivityRoutePicker(courses: viewModel) { course in
                viewModel.savedCourse = nil
                selected = course.summary
            }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: Self.gpxTypes) { result in
            switch result {
            case .success(let url): Task { await viewModel.importCourse(from: url) }
            case .failure(let error): viewModel.errorMessage = error.localizedDescription
            }
        }
        .navigationDestination(item: $selected) { course in
            CourseDetailScreen(courseID: course.id, coursesViewModel: viewModel)
        }
        .alert("Rename Course", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let course = renaming { Task { await viewModel.rename(course, to: newName) } }
            }
            .disabled(!CoursesViewModel.isValidName(newName))
            Button("Cancel", role: .cancel) {}
        }
        .alert(
            "Delete \(deleting?.name ?? "Course")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
        ) {
            Button("Delete", role: .destructive) {
                if let course = deleting { Task { await viewModel.delete(course) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It's taken off the planned workouts and races that have it. This can't be undone.")
        }
        .alert(
            "Courses", isPresented: Binding(get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }),
            presenting: viewModel.errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }
}

/// One course (IOS-158): its map and elevation, with rename, Edit Course on the map (IOS-162) and delete.
struct CourseDetailScreen: View {
    @State private var viewModel: CourseViewModel?
    let courseID: UUID
    let coursesViewModel: CoursesViewModel
    let model: TrainingModel
    @Environment(\.activityRouteSource) private var routeSource
    @Environment(\.dismiss) private var dismiss
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var isConfirmingDelete = false
    @State private var destination: CourseCardDestination?
    /// The course is being changed on the map (IOS-162).
    @State private var isEditing = false

    init(courseID: UUID, coursesViewModel: CoursesViewModel) {
        self.courseID = courseID
        self.coursesViewModel = coursesViewModel
        self.model = coursesViewModel.model
    }

    var body: some View {
        Form {
            if let viewModel {
                CourseCardsSection(viewModel: viewModel, destination: $destination, showsName: false)
            }
            Section {
                Button("Delete Course", role: .destructive) { isConfirmingDelete = true }
                    .frame(maxWidth: .infinity)
            }
        }
        .courseCardDestinations($destination, viewModel: viewModel)
        .navigationTitle(viewModel?.name ?? TrainingModel.untitledCourseName)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Rename", systemImage: "pencil") {
                    newName = viewModel?.name ?? ""
                    isRenaming = true
                }
            }
            if routeSource != nil, viewModel?.course != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit Course", systemImage: CourseDrawingPlan.systemImage) { isEditing = true }
                }
            }
        }
        .courseDrawing(isPresented: $isEditing) {
            if let routeSource, let course = viewModel?.course {
                CourseDrawingView(library: routeSource.library, courses: coursesViewModel, editing: course) { saved in
                    isEditing = false
                    if saved != nil { Task { await viewModel?.load() } }
                }
            }
        }
        .task {
            if viewModel == nil { viewModel = makeViewModel() }
            await viewModel?.load()
        }
        .alert("Rename Course", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Rename") { Task { await rename() } }
                .disabled(!CoursesViewModel.isValidName(newName))
            Button("Cancel", role: .cancel) {}
        }
        .alert(deleteTitle, isPresented: $isConfirmingDelete) {
            Button("Delete", role: .destructive) { Task { await delete() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It's taken off the planned workouts and races that have it. This can't be undone.")
        }
    }

    private var deleteTitle: String { "Delete \(viewModel?.name ?? "Course")?" }

    private var summary: CourseSummary? { model.courses.first { $0.id == courseID } }

    /// The course's view model, with its map from the athlete's maps.
    private func makeViewModel() -> CourseViewModel {
        CourseViewModel(courseID: courseID, model: model, makeMap: ActivityRouteSource.courseMapMaker(routeSource))
    }

    private func rename() async {
        guard let summary else { return }
        if await coursesViewModel.rename(summary, to: newName) { await viewModel?.load() }
    }

    private func delete() async {
        guard let summary else { return }
        if await coursesViewModel.delete(summary) { dismiss() }
    }
}
