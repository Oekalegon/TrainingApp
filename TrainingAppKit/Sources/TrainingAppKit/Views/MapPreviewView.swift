import GeoCore
import MapLibrary
import MapUI
import SwiftUI

/// Where one of the athlete's maps is (MVP4-101, MVP4-104): all maps as one, looking at the area of the one chosen in
/// More ▸ Developer ▸ Maps on This Phone.
struct MapPreviewView: View {
    let library: MapLibrary
    let map: MapItem
    @State private var maps: OpenedMaps?
    /// Not of an activity: automatic, so dark in the evening (IOS-149).
    private let mapType = MapType.automatic
    /// Whether it is dark now; read when the view appears and when the app comes back, not on every render.
    @State private var isNight = MapType.isNight(at: .now)
    @Environment(\.scenePhase) private var scenePhase
    @State private var center = Coordinate(latitude: 0, longitude: 0)
    @State private var zoom = 3.0

    var body: some View {
        GeometryReader { geometry in
            Group {
                if let maps {
                    if let failure = maps.failures.first(where: { $0.id == map.id }) {
                        ContentUnavailableView("Map Not Available", systemImage: "exclamationmark.triangle", description: Text(failure.message))
                    } else if let source = WorldOverview.display(over: maps.source) {
                        MapView(source: source, style: mapType.style(isNight: isNight), center: $center, zoom: $zoom, bearing: .constant(0))
                            .appMapTerrain()
                            .accessibilityLabel("Map")
                            .accessibilityHint("Pan and pinch to look around.")
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .task { open(viewSize: geometry.size) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { isNight = MapType.isNight(at: .now) }
        }
        .navigationTitle(map.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func open(viewSize: CGSize) {
        guard maps == nil else { return }
        let all = library.openAll()
        if let bounds = all.maps.first(where: { $0.id == map.id })?.bounds {
            center = WebMercator.center(of: bounds)
            zoom = WebMercator.zoom(fitting: bounds, width: viewSize.width, height: viewSize.height)
        }
        maps = all
    }
}
