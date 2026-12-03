import GeoCore
import MapLibrary
import MapUI
import SwiftUI

/// A route drawn over the athlete's maps (MVP4-101, MVP4-104). Where there is no map to show it says why, in words, and not an
/// empty frame: no map yet, the route is outside the maps, or none can be opened.
public struct RouteMapView: View {
    /// Not `@State`: the model is `@Observable` and owned by the caller, and a `@State` copy would keep the first model when the caller
    /// passes another one (a second GPX file) into the same view.
    private let viewModel: RouteMapViewModel
    public init(viewModel: RouteMapViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        GeometryReader { geometry in
            content
                .frame(width: geometry.size.width, height: geometry.size.height)
                .task(id: LoadKey(size: geometry.size, maps: viewModel.library.allMapsKey)) { viewModel.load(viewSize: geometry.size) }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle:
            ProgressView()
        case .noMap:
            message("No Map", systemImage: "map", text: "Add a map in Athlete, under Maps, to see your route on it.")
        case .outsideMaps:
            message("Outside Your Maps", systemImage: "map", text: "This route is not on any of your maps. Add one that covers it.")
        case .failed(let text):
            message("Map Not Available", systemImage: "exclamationmark.triangle", text: text)
        case .ready(let ready):
            RouteMapReadyView(ready: ready)
                // A new map (or a new route position) is a new view: the kit reads its source once, when the view is made.
                .id(ready.maps.key)
        }
    }

    /// What the map is loaded for: another size, or another set of maps, loads it again.
    private struct LoadKey: Equatable {
        let size: CGSize
        let maps: String
    }

    private func message(_ title: LocalizedStringKey, systemImage: String, text: String) -> some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(text))
    }
}

/// The map itself, with the centre and zoom the athlete changes by panning and pinching, starting where the route fits.
private struct RouteMapReadyView: View {
    let ready: RouteMapViewModel.Ready
    @State private var center: Coordinate
    @State private var zoom: Double

    init(ready: RouteMapViewModel.Ready) {
        self.ready = ready
        _center = State(initialValue: ready.center)
        _zoom = State(initialValue: ready.zoom)
    }

    var body: some View {
        MapView(source: ready.source, center: $center, zoom: $zoom, bearing: .constant(0), overlays: [ready.overlay])
            .accessibilityLabel("Map of the route")
            .accessibilityHint("Pan and pinch to look around.")
    }
}
