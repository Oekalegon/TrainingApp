import GeoCore
import MapLibrary
import MapUI
import SwiftUI
import TrainingCore

/// The Map tab (MVP4-101): all the athlete's maps as one (MVP4-104) across the whole screen, under the status bar and the tab bar,
/// with the athlete's position highlighted and a button that centres on it. The world overview shows wherever no map
/// was added (MVP4-103). Maps come from the Mac (MVP4-106); the phone doesn't build
/// or add them (MVP4-105, IOS-113). New Course draws a course where the map is looking (IOS-162).
struct MapTabView: View {
    let library: MapLibrary
    /// Where a drawn course is saved.
    let model: TrainingModel
    @State private var courses: CoursesViewModel?
    /// A course is being drawn (IOS-162).
    @State private var isDrawing = false
    /// The course just drawn, noted once the drawing has closed.
    @State private var drawnCourse: CourseSummary?
    @State private var location = LocationModel()
    @State private var maps: OpenedMaps?
    /// The map looks at the athlete or their maps once, when the tab first opens; a map added later doesn't move it.
    @State private var hasOpened = false
    /// Not of an activity: automatic, so dark in the evening (IOS-149).
    private let mapType = MapType.automatic
    /// Whether it is dark now; read when the view appears and when the app comes back, not on every render.
    @State private var isNight = MapType.isNight(at: .now)
    @State private var center = Coordinate(latitude: 20, longitude: 0)
    @State private var zoom = 2.0
    @State private var bearing = 0.0
    /// The first position found moves the map to it, once; after that the athlete moves it.
    @State private var centresOnFirstFix = true
    /// The size of the map, for fitting a whole map into it (it spans the screen, so it is known once the view is on screen).
    @State private var viewSize = CGSize(width: 400, height: 800)
    @State private var isShowingLocationOff = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            mapLayer.ignoresSafeArea()
            // Left out, not hidden, while the empty state shows: there is nothing to centre on, and a hidden button would still be
            // tapped and read out by VoiceOver.
            if hasSomethingToDraw { controls }
        }
        .alert("Location Is Off", isPresented: $isShowingLocationOff) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Allow Training to use your location in Settings to see where you are on the map.")
        }
        .courseDrawing(isPresented: $isDrawing, onDismiss: {
            // Where it went: the note the Map tab shows once the drawing is gone.
            courses?.savedCourse = drawnCourse
            drawnCourse = nil
        }) {
            if let courses {
                CourseDrawingView(library: library, courses: courses, start: (center, zoom)) { course in
                    drawnCourse = course?.summary
                    isDrawing = false
                }
            }
        }
        .modifier(CourseFromActivityAlerts(courses: courses, showsErrors: false))
        .task { if courses == nil { courses = CoursesViewModel(model: model) } }
        .task(id: library.allMapsKey) { open() }
        .onAppear { location.start() }
        .onDisappear { location.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { location.start(); isNight = MapType.isNight(at: .now) } else { location.stop() }
        }
        .onChange(of: location.coordinate) { _, found in
            guard centresOnFirstFix, let found else { return }
            centresOnFirstFix = false
            look(at: found)
        }
    }

    @ViewBuilder
    private var mapLayer: some View {
        GeometryReader { proxy in
            Color.clear.onChange(of: proxy.size, initial: true) { _, size in viewSize = size }
            if let source = WorldOverview.display(over: maps?.source) {
                ZStack {
                    // The athlete's maps as one with the world overview under them; the overview alone while there is no map.
                    MapView(source: source, style: mapType.style(isNight: isNight), center: $center, zoom: $zoom, bearing: $bearing)
                        .appMapTerrain()
                        // The map view reads its source and style once: another set of maps or another look is a new view.
                        .id((maps?.key ?? "") + mapType.resolved(isNight: isNight).rawValue)
                        .accessibilityLabel("Map")
                        .accessibilityHint("Pan and pinch to look around.")
                    if let coordinate = location.coordinate {
                        UserLocationDotView(
                            coordinate: coordinate, accuracy: location.accuracy, center: center, zoom: zoom, bearing: bearing,
                            size: proxy.size)
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("No Map", systemImage: "map")
                } description: {
                    Text("Maps of where you train come from your Mac: see More, under Mac.")
                }
            }
        }
        .background(.background)
    }

    /// The buttons over the map, in the safe area so the status bar and the tab bar don't cover them.
    private var controls: some View {
        VStack(spacing: 12) {
            locationButton
            Button { isDrawing = true } label: {
                Image(systemName: CourseDrawingPlan.systemImage).frame(width: 24, height: 24)
            }
            .accessibilityLabel("New Course")
            .accessibilityHint("Draws a course on the map, where it is looking.")
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .disabled(courses == nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var locationButton: some View {
        Button { centreOnMe() } label: {
            Image(systemName: location.denied ? "location.slash" : (location.isFollowing && location.coordinate != nil ? "location.fill" : "location"))
                .frame(width: 24, height: 24)
        }
        .accessibilityLabel("Centre on my location")
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
    }

    private func centreOnMe() {
        location.start()
        if let coordinate = location.coordinate {
            centresOnFirstFix = false
            look(at: coordinate)
        } else if location.denied {
            isShowingLocationOff = true
        } else {
            // The position isn't known yet: the first one found moves the map.
            centresOnFirstFix = true
        }
    }

    /// Whether there is a map to show: one of the athlete's, or the world overview.
    private var hasSomethingToDraw: Bool { maps?.source != nil || WorldOverview.source != nil }

    private func look(at coordinate: Coordinate) {
        let view = MapTabPlan.view(at: coordinate, mapBounds: maps?.bounds ?? [], zoom: zoom)
        center = view.center
        zoom = view.zoom
    }

    /// Opens all the maps, and the first time looks at the athlete's position, or at the maps while it isn't known.
    private func open() {
        guard maps?.key != library.allMapsKey else { return }
        let all = library.openAll()
        maps = all
        guard !hasOpened else { return }
        hasOpened = true
        BuiltMaps.removeLeftoverDownloads()
        if let view = MapTabPlan.viewOnOpening(position: location.coordinate, mapBounds: all.bounds, viewSize: viewSize) {
            center = view.center
            zoom = view.zoom
        }
    }
}
