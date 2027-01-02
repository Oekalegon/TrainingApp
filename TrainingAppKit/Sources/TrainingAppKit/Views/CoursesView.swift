import GeoCore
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
                    AskingDeleteButton { deleting = course }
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
            Text("It's taken off the planned workouts, races and workout templates that have it. This can't be undone.")
        }
        .alert(
            "Courses", isPresented: Binding(get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }),
            presenting: viewModel.errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }
}

/// One course (IOS-158): its map at the top, fading into the background as an activity's does, with its distance and
/// location under it (APP-88), its elevation, and rename, Edit Course on the map (IOS-162) and delete.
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
    @State private var placeName: String?
    /// The town and country, for the section under the map.
    @State private var locationName: String?
    @State private var headerNameHeight = 0.0
    @State private var headerTop = 0.0
    @State private var isHeaderScrolledAway = false
    /// The map isn't of an activity, so an automatic map is dark by the clock, as the Map tab's (IOS-149).
    @State private var isNight = MapType.isNight(at: .now)
    @Environment(\.activityPlaceNames) private var placeNames
    @Environment(\.courseLocations) private var courseLocations

    init(courseID: UUID, coursesViewModel: CoursesViewModel) {
        self.courseID = courseID
        self.coursesViewModel = coursesViewModel
        self.model = coursesViewModel.model
    }

    var body: some View {
        List {
            if let viewModel, let picture = headerPicture {
                ActivityHeader(
                    name: viewModel.name, place: placeName, sport: nil, sportTint: nil,
                    date: nil, tags: [],
                    weather: nil, picture: picture, top: headerTop, nameHeight: $headerNameHeight
                ) {
                    destination = .map
                }
            }
            if let course = viewModel?.course {
                ActivityDetailsGrid(
                    figures: [
                        ActivityDetailFigure(
                            kind: .distance, label: "Distance",
                            value: ActivityDistanceTrack.axisText(meters: course.distanceMeters, in: .deviceDefault))
                    ],
                    location: locationName, title: "Course Details")
            }
            if let viewModel {
                CourseCardsSection(viewModel: viewModel, destination: $destination, showsName: false, showsMap: false)
            }
            Section {
                Button("Delete Course", role: .destructive) { isConfirmingDelete = true }
                    .frame(maxWidth: .infinity)
            }
        }
        // With the picture, the name is over it until it has scrolled away.
        .navigationTitle(headerPicture == nil || isHeaderScrolledAway ? viewModel?.name ?? TrainingModel.untitledCourseName : "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .modifier(ActivityHeaderBackdrop(
            picture: headerPicture, nameHeight: headerNameHeight, top: $headerTop, isScrolledAway: $isHeaderScrolledAway
        ))
        .courseCardDestinations($destination, viewModel: viewModel)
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
                    if saved != nil { Task { await load() } }
                }
            }
        }
        .task {
            if viewModel == nil { viewModel = makeViewModel() }
            await load()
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
            Text("It's taken off the planned workouts, races and workout templates that have it. This can't be undone.")
        }
        // Last, so that the header's backdrop, which draws the map, sees it (IOS-149).
        .environment(\.mapIsNight, isNight)
    }

    /// The course's map, once read; `nil` without maps on this device, and the screen then has no picture.
    private var headerPicture: ActivityHeaderPicture? {
        viewModel?.map.map { .route($0) }
    }

    /// Reads the course, and then the names of the place it starts at.
    private func load() async {
        await viewModel?.load()
        // From the course's points, so that it is said without maps on this device too.
        guard let first = viewModel?.course?.points.first else { return }
        let start = Coordinate(latitude: first.latitude, longitude: first.longitude)
        let key = ActivityPlaceNames.key(start: start)
        if let placeNames { placeName = await placeNames.name(activityID: key, start: start) }
        if let courseLocations { locationName = await courseLocations.name(activityID: key, start: start) }
    }

    private var deleteTitle: String { "Delete \(viewModel?.name ?? "Course")?" }

    private var summary: CourseSummary? { model.courses.first { $0.id == courseID } }

    /// The course's view model, with its map from the athlete's maps.
    private func makeViewModel() -> CourseViewModel {
        CourseViewModel(courseID: courseID, model: model, makeMap: ActivityRouteSource.courseMapMaker(routeSource))
    }

    private func rename() async {
        guard let summary else { return }
        if await coursesViewModel.rename(summary, to: newName) { await load() }
    }

    private func delete() async {
        guard let summary else { return }
        if await coursesViewModel.delete(summary) { dismiss() }
    }
}
