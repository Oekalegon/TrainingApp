#if os(macOS)
import GeoCore
import SwiftUI
import TrainingCore

/// What the middle of the Mac's window shows: the plan (graphs and calendar) or a map. The map has no track on it,
/// unless it was opened by clicking a workout's map in the inspector.
@Observable
@MainActor
final class MainContent {
    enum Kind: String, CaseIterable, Identifiable {
        case plan, map

        var id: Self { self }
        var title: String { self == .plan ? "Plan" : "Map" }
        var symbolName: String { self == .plan ? "calendar" : "map" }
    }

    /// The route of a workout, or of a course, with the look its map has and what is picked on it.
    struct Track {
        let map: RouteMapViewModel
        let isNight: Bool
        let mapType: MapType
        /// What is picked in the panel beside the map, and where the pointer is in its charts.
        let highlight: WorkoutPanelHighlight
        /// The part of the route a picked span covers.
        let stretch: (ClosedRange<Double>) -> [Coordinate]
        /// Where the route is at the pointer.
        let marker: (Double) -> Coordinate?
    }

    enum Shown {
        /// The map alone.
        case nothing
        case workout(Track)
        case course(UUID)
    }

    private(set) var kind = Kind.plan
    private(set) var shown = Shown.nothing
    /// A course is being changed on the map; nothing else takes its place until that ends.
    var isEditingCourse = false {
        didSet {
            // Another course may have come to the panel meanwhile, as one imported then.
            if oldValue, !isEditingCourse, kind == .map, let panelCourseID { shown = .course(panelCourseID) }
        }
    }
    /// What is picked in the course's panel, for the course on the map.
    let courseHighlight = WorkoutPanelHighlight()
    @ObservationIgnored private var highlightedCourseID: UUID?
    /// The course in the panel beside the main view; `nil` while the panel shows something else.
    @ObservationIgnored private var panelCourseID: UUID?

    /// The route of the workout in the panel beside the main view, for the map to show when it is switched to.
    @ObservationIgnored private var panel: Track?

    /// The view chosen in the toolbar: the map with the panel's route on it, if it has one.
    func choose(_ kind: Kind) {
        guard !isEditingCourse else { return }
        self.kind = kind
        shown = panel.map(Shown.workout) ?? .nothing
    }

    /// The panel shows a workout with a route: the map shows it too, while it is up.
    func panelShows(_ track: Track) {
        panel = track
        if kind == .map, !isEditingCourse { shown = .workout(track) }
    }

    /// The panel shows a workout without a route: no other workout's stays on the map.
    func panelShowsNoRoute() {
        panel = nil
        if case .workout = shown { shown = .nothing }
    }

    /// The panel shows a course: the map shows it too, while it is up. What was picked on another one goes here,
    /// before anything can be picked on this one.
    func panelShows(courseID: UUID) {
        panelCourseID = courseID
        forgetPick(unlessOn: courseID)
        if kind == .map, !isEditingCourse { shown = .course(courseID) }
    }

    /// The panel with the course `id` is gone.
    func panelClosed(courseID id: UUID) {
        if panelCourseID == id { panelCourseID = nil }
    }

    /// Whether `id` is the course being changed on the map.
    func isEditing(courseID id: UUID) -> Bool {
        guard isEditingCourse, case .course(let shownID) = shown else { return false }
        return shownID == id
    }

    /// The panel that had `map` is gone. A route it put on the map stays there.
    func panelClosed(_ map: RouteMapViewModel?) {
        if panel?.map === map { panel = nil }
    }

    /// The map with a workout's route on it.
    func show(_ track: Track) {
        guard !isEditingCourse else { return }
        shown = .workout(track)
        kind = .map
    }

    /// The map with a course on it.
    func show(courseID: UUID) {
        guard !isEditingCourse else { return }
        forgetPick(unlessOn: courseID)
        shown = .course(courseID)
        kind = .map
    }

    /// What was picked on another course means nothing on `courseID`.
    private func forgetPick(unlessOn courseID: UUID) {
        if courseID != highlightedCourseID { courseHighlight.span = nil }
        highlightedCourseID = courseID
    }
}

extension EnvironmentValues {
    /// The window's main content, for the inspector to show a route in; `nil` outside the planning window.
    @Entry var mainContent: MainContent?
}

/// A route filling the main content: it can be panned and zoomed, goes to what is picked in the panel and marks where
/// the pointer is in its charts.
struct MainRouteMapView: View {
    let track: MainContent.Track
    /// A model of its own, so its size and position don't move the inspector's map.
    @State private var map: RouteMapViewModel
    @State private var stretch: [Coordinate] = []

    init(track: MainContent.Track) {
        self.track = track
        _map = State(
            initialValue: RouteMapViewModel(
                route: track.map.route, library: track.map.library, supply: track.map.supply))
    }

    var body: some View {
        RouteMapView(
            viewModel: map, topInset: 0, bottomInset: 0, showsCredit: false,
            marker: track.highlight.hovered.flatMap(track.marker), highlight: stretch, zoomsToHighlight: true)
            .environment(\.mapIsNight, track.isNight)
            .environment(\.activityMapType, track.mapType)
            .onChange(of: track.highlight.span, initial: true) { _, span in stretch = span.map(track.stretch) ?? [] }
            // The Map view opens here next time.
            .onDisappear { map.camera?.store() }
            .overlay(alignment: .topTrailing) {
                if case .ready = map.state {
                    MapCredit().padding(8)
                }
            }
    }
}

/// A course filling the main content, where it is also changed (IOS-162).
struct MainCourseMapView: View {
    let courseID: UUID
    let viewModel: MonthCalendarViewModel
    let main: MainContent
    @Environment(\.activityRouteSource) private var routeSource
    @State private var course: CourseViewModel?

    var body: some View {
        Group {
            if main.isEditingCourse, let routeSource, let edited = course?.course {
                CourseDrawingView(
                    library: routeSource.library, courses: viewModel.courses, editing: edited, isEmbedded: true
                ) { _ in
                    main.isEditingCourse = false
                }
            } else if let course, let map = course.map {
                MainRouteMapView(track: track(course, map: map))
                    // A changed course is another map.
                    .id(ObjectIdentifier(map))
                    .overlay(alignment: .topLeading) {
                        Button("Edit Course", systemImage: "pencil") { main.isEditingCourse = true }
                            .buttonStyle(.glass)
                            .controlSize(.large)
                            .padding(12)
                    }
            } else if course?.state == .loading || course == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "No Map", systemImage: "map", description: Text("This course can’t be shown on a map."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // Again after a change, and when the maps arrive.
        .task(id: LoadKey(revision: viewModel.revision, course: viewModel.courses.courses.first { $0.id == courseID }, hasMaps: routeSource != nil)) {
            course = await CourseViewModel.loaded(
                course, courseID: courseID, model: viewModel.model,
                makeMap: ActivityRouteSource.courseMapMaker(routeSource))
        }
        .onDisappear { main.isEditingCourse = false }
    }

    private struct LoadKey: Equatable {
        let revision: Int
        let course: CourseSummary?
        let hasMaps: Bool
    }

    private func track(_ course: CourseViewModel, map: RouteMapViewModel) -> MainContent.Track {
        let route = map.route
        let length = course.elevation?.distanceMeters ?? route.length
        return MainContent.Track(
            map: map, isNight: MapType.isNight(at: .now), mapType: .automatic, highlight: main.courseHighlight,
            stretch: {
                CourseRouteLine.coordinates(
                    fromDistance: $0.lowerBound, to: $0.upperBound, ofCourseLength: length, on: route)
            },
            marker: { CourseRouteLine.coordinate(atDistance: $0, ofCourseLength: length, on: route) })
    }
}
#endif
