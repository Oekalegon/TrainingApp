import FeatureStore
import Foundation
import GeoCore
import MapLibrary
import Observation
import TrackOverlays
import Tracks

/// What a map of one route shows (MVP4-101): the athlete's maps as one (MVP4-104) with the route drawn over them, or the reason
/// there is no map to show. The route comes from outside (the workout's route from Health, a planned workout's course, later);
/// this only decides what to show.
@MainActor
@Observable
public final class RouteMapViewModel {
    /// Everything a map view needs to draw.
    public struct Ready {
        public let maps: OpenedMaps
        /// The maps with the world overview under them.
        public let source: any CellSource
        public let center: Coordinate
        public let zoom: Double
        /// One overlay for the model's life, so the map keeps its drawn image when the view is built again.
        public let overlay: RouteOverlay
    }

    public enum State {
        case idle
        /// The library has no map: say how to add one.
        case noMap
        /// The route is outside all the maps.
        case outsideMaps
        case ready(Ready)
        /// No map could be opened.
        case failed(String)
    }

    public private(set) var state: State = .idle
    public let route: Route
    let library: MapLibrary
    /// Whether a map the route lacks is asked of the athlete's Mac (MVP4-107): only for a workout's route on a paired
    /// iPhone, not for a GPX file.
    let asksMac: Bool

    public convenience init(route: Route, library: MapLibrary) {
        self.init(route: route, library: library, asksMac: false)
    }

    init(route: Route, library: MapLibrary, asksMac: Bool) {
        self.route = route
        self.library = library
        self.asksMac = asksMac
    }

    /// What is said when the route is outside all the maps.
    var outsideMapsText: String {
        let outside = "This route is not on any of your maps."
        return asksMac ? outside + " Your Mac is asked for it the next time Training connects to it." : outside
    }

    /// Opens the maps and works out what to show; call again when the view's size or the library's maps change.
    ///
    /// - Parameters:
    ///   - viewSize: The map view's size in points, so the route fits it.
    ///   - topInset: Points at the top the route stays out of.
    ///   - bottomInset: Points at the bottom the route stays out of.
    public func load(viewSize: CGSize, topInset: Double = 0, bottomInset: Double = 0) {
        guard !library.maps.isEmpty else {
            state = .noMap
            return
        }
        // Maps that are already open are kept: opening them again would drop the drawn image.
        var previous: Ready?
        if case .ready(let ready) = state, ready.maps.key == library.allMapsKey { previous = ready }
        let maps = previous?.maps ?? library.openAll()
        guard let combined = maps.source, let source = previous?.source ?? WorldOverview.display(over: combined) else {
            state = .failed(maps.failures.first?.message ?? MapLibraryError.noMap.localizedDescription)
            return
        }
        let plan = RouteMapPlan.make(
            routeBounds: route.boundingBox, mapBounds: maps.bounds, viewSize: viewSize, topInset: topInset, bottomInset: bottomInset)
        switch plan {
        case .outsideMaps:
            state = .outsideMaps
        case .show(let center, let zoom):
            state = .ready(Ready(
                maps: maps, source: source, center: center, zoom: zoom, overlay: previous?.overlay ?? RouteOverlay(route: route)))
        }
    }
}
