#if os(macOS)
import GeoCore
import MapLibrary
import MapUI
import SwiftUI
import TrainingCore

/// The Map view of the Mac's main content: all the athlete's maps, with no track on them. It opens where a map was last
/// seen, else where the Mac is, else where the latest workout with a route was.
struct MacMapView: View {
    let library: MapLibrary
    let model: TrainingModel
    @State private var location = LocationModel()
    @State private var maps: OpenedMaps?
    @State private var center = Coordinate(latitude: 20, longitude: 0)
    @State private var zoom = 2.0
    @State private var bearing = 0.0
    /// Whether the map looks at a real place yet: the whole world it starts with is not remembered.
    @State private var isPlaced = false
    /// The next position found moves the map to it: on opening without a remembered place, or asked for.
    @State private var followsNextFix = false
    @State private var isNight = MapType.isNight(at: .now)
    @State private var isShowingLocationOff = false

    var body: some View {
        GeometryReader { proxy in
            if let source = WorldOverview.display(over: maps?.source) {
                ZStack {
                    MapView(
                        source: source, style: MapType.automatic.style(isNight: isNight), center: $center, zoom: $zoom,
                        bearing: $bearing)
                        .appMapTerrain()
                        // The map view reads its source and style once.
                        .id((maps?.key ?? "") + MapType.automatic.resolved(isNight: isNight).rawValue)
                        .accessibilityLabel("Map")
                    if let coordinate = location.coordinate {
                        UserLocationDotView(
                            coordinate: coordinate, accuracy: location.accuracy, center: center, zoom: zoom,
                            bearing: bearing, size: proxy.size)
                    }
                }
            } else {
                ContentUnavailableView(
                    "No Map", systemImage: "map",
                    description: Text("Maps are built for the places of your workouts while Training is open."))
            }
        }
        .overlay(alignment: .topTrailing) {
            Button("Centre on my location", systemImage: location.denied ? "location.slash" : "location") {
                centreOnMe()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .help("Centre on my location")
            .padding(12)
        }
        .alert("Location Is Off", isPresented: $isShowingLocationOff) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Allow Training to use your location in System Settings ▸ Privacy & Security ▸ Location Services.")
        }
        .task(id: library.allMapsKey) { maps = library.openAll() }
        .task { await open() }
        .onDisappear {
            location.stop()
            remember()
        }
        .onChange(of: location.coordinate) { _, found in
            guard followsNextFix, let found else { return }
            followsNextFix = false
            look(at: found)
        }
        // Once the map rests, so a drag isn't written at every step.
        .task(id: [center.latitude, center.longitude, zoom]) {
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            remember()
        }
    }

    private func open() async {
        isNight = MapType.isNight(at: .now)
        location.start()
        if let camera = MapCamera.stored() {
            center = camera.center
            zoom = camera.zoom
            isPlaced = true
            return
        }
        followsNextFix = true
        // Until the Mac says where it is, or for good when it may not.
        if let place = await latestPlace(), followsNextFix {
            look(at: place)
        }
    }

    /// Where the latest workout with a route started; `nil` without one in the last two years.
    private func latestPlace() async -> Coordinate? {
        let now = Date.now
        let since = now.addingTimeInterval(-2 * 365 * 86_400)
        let activities = (try? await model.stores.activityStore.activities(in: since...now)) ?? []
        for activity in activities.sorted(by: { $0.start > $1.start }) {
            if let point = (try? await model.route(activityID: activity.id))?.points.first {
                return Coordinate(latitude: point.latitude, longitude: point.longitude)
            }
        }
        return nil
    }

    private func centreOnMe() {
        location.start()
        if let coordinate = location.coordinate {
            look(at: coordinate)
        } else if location.denied {
            isShowingLocationOff = true
        } else {
            followsNextFix = true
        }
    }

    private func look(at coordinate: Coordinate) {
        let view = MapTabPlan.view(at: coordinate, mapBounds: maps?.bounds ?? library.openAll().bounds, zoom: zoom)
        center = view.center
        zoom = view.zoom
        isPlaced = true
    }

    private func remember() {
        // Also a place the athlete panned to from the whole world.
        guard isPlaced || zoom != 2 else { return }
        MapCamera(center: center, zoom: zoom).store()
    }
}
#endif
