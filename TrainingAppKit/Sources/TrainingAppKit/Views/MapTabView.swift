import GeoCore
import MapLibrary
import MapUI
import SwiftUI

/// The Map tab (MVP4-101): all the athlete's maps as one (MVP4-104) across the whole screen, under the status bar and the tab bar,
/// with the athlete's position highlighted and a button that centres on it. The world overview shows wherever no map
/// was added (MVP4-103). Maps are made on the Mac and added from Files; the phone doesn't build them (MVP4-105).
struct MapTabView: View {
    let library: MapLibrary
    @State private var location = LocationModel()
    @State private var maps: OpenedMaps?
    /// The map looks at the athlete or their maps once, when the tab first opens; a map added later doesn't move it.
    @State private var hasOpened = false
    @State private var center = Coordinate(latitude: 20, longitude: 0)
    @State private var zoom = 2.0
    @State private var bearing = 0.0
    /// The first position found moves the map to it, once; after that the athlete moves it.
    @State private var centresOnFirstFix = true
    /// The size of the map, for fitting a whole map into it (it spans the screen, so it is known once the view is on screen).
    @State private var viewSize = CGSize(width: 400, height: 800)
    @State private var isShowingMaps = false
    @State private var isShowingLocationOff = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            mapLayer.ignoresSafeArea()
            // Left out, not hidden, while the empty state shows: it has its own buttons, and a hidden one would still be tapped and
            // read out by VoiceOver.
            if hasSomethingToDraw { controls }
        }
        .sheet(isPresented: $isShowingMaps) {
            NavigationStack {
                MapsView(library: library)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { isShowingMaps = false } } }
            }
        }
        .alert("Location Is Off", isPresented: $isShowingLocationOff) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Allow TrainingApp to use your location in Settings to see where you are on the map.")
        }
        .task(id: library.allMapsKey) { open() }
        .onAppear { location.start() }
        .onDisappear { location.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { location.start() } else { location.stop() }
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
                    MapView(source: source, center: $center, zoom: $zoom, bearing: $bearing)
                        // The map view reads its source once: another set of maps is a new view.
                        .id(maps?.key ?? "")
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
                    Text("Add a map to see where you are and where your routes go.")
                } actions: {
                    Button("Add a Map") { isShowingMaps = true }
                }
            }
        }
        .background(.background)
    }

    /// The buttons over the map, in the safe area so the status bar and the tab bar don't cover them.
    private var controls: some View {
        VStack(spacing: 12) {
            Button { centreOnMe() } label: {
                Image(systemName: location.denied ? "location.slash" : (location.isFollowing && location.coordinate != nil ? "location.fill" : "location"))
                    .frame(width: 24, height: 24)
            }
            .accessibilityLabel("Centre on my location")
            Button { isShowingMaps = true } label: {
                Image(systemName: "map").frame(width: 24, height: 24)
            }
            .accessibilityLabel("Maps")
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.horizontal, 12)
        .padding(.top, 8)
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
