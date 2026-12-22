import FeatureStore
import Foundation
import GeoCore
import MapLibrary
import MapStyle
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
        /// The same route with the dark edge, for the dark map (see ``AppAccent/routeStyle(onDark:)``).
        public let darkOverlay: RouteOverlay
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

    /// Where a map the route lacks comes from, which decides what is said while there is none.
    enum Supply: Equatable {
        /// Nowhere: the athlete's maps are what they are (a GPX file, an iPhone that isn't paired with a Mac).
        case fixed
        /// The athlete's Mac is asked for it (MVP4-107): a workout's route on a paired iPhone.
        case askedOfMac
        /// It is built here, by itself (MVP4-107, part b): a workout's route on the Mac.
        case builtHere
    }

    public private(set) var state: State = .idle
    public let route: Route
    let library: MapLibrary
    let supply: Supply
    /// Where the athlete moved the map to, in a view of `size`. A new set of maps (more blocks built on the Mac,
    /// MVP4-107) makes a new map view, which opens here instead of jumping back to the route; a view of another size
    /// fits the route again. Not observed: the map view itself shows where it is.
    @ObservationIgnored private var seen: MapCamera?
    @ObservationIgnored private var moved: (center: Coordinate, zoom: Double, size: CGSize)?
    @ObservationIgnored private var lastSize: CGSize?

    public convenience init(route: Route, library: MapLibrary) {
        self.init(route: route, library: library, supply: .fixed)
    }

    init(route: Route, library: MapLibrary, supply: Supply) {
        self.route = route
        self.library = library
        self.supply = supply
    }

    /// What is said when there are no maps at all.
    var noMapText: String {
        switch supply {
        case .fixed, .askedOfMac:
            "Maps of where you train come from your Mac: see More, under Mac."
        case .builtHere:
            "Maps are built for the places of your workouts while Training is open, a few at a time. This one is next."
        }
    }

    /// What is said when the route is outside all the maps.
    var outsideMapsText: String {
        let outside = "This route is not on any of your maps."
        switch supply {
        case .fixed:
            return outside
        case .askedOfMac:
            return outside + " Your Mac is asked for it the next time Training connects to it."
        case .builtHere:
            return "The map of this route hasn't been built yet. It is built next, and shows here when it is done."
        }
    }

    /// Opens the maps and works out what to show; call again when the view's size or the library's maps change.
    ///
    /// - Parameters:
    ///   - viewSize: The map view's size in points, so the route fits it.
    ///   - topInset: Points at the top the route stays out of.
    ///   - bottomInset: Points at the bottom the route stays out of.
    public func load(viewSize: CGSize, topInset: Double = 0, bottomInset: Double = 0) {
        defer { lastSize = viewSize }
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
            if lastSize != viewSize { moved = nil }
            let kept = moved.flatMap { $0.size == viewSize ? $0 : nil }
            state = .ready(Ready(
                maps: maps, source: source, center: kept?.center ?? center, zoom: kept?.zoom ?? zoom,
                overlay: previous?.overlay ?? RouteOverlay(route: route, style: AppAccent.routeStyle(onDark: false)),
                darkOverlay: previous?.darkOverlay ?? RouteOverlay(route: route, style: AppAccent.routeStyle(onDark: true))))
        }
    }

    /// Where the map looks now, as far as this model knows; `nil` before it shows.
    var camera: MapCamera? {
        if let seen { return seen }
        if let moved { return MapCamera(center: moved.center, zoom: moved.zoom) }
        guard case .ready(let ready) = state else { return nil }
        return MapCamera(center: ready.center, zoom: ready.zoom)
    }

    /// Notes where a map that follows picks looks now, for ``camera`` alone: its next load shows the whole route again,
    /// not the stretch it happened to be on.
    func see(center: Coordinate, zoom: Double) {
        seen = MapCamera(center: center, zoom: zoom)
    }

    /// Remembers where the athlete moved the map, so that the next ``load(viewSize:topInset:bottomInset:)`` in a view of
    /// the same size opens there.
    func keep(center: Coordinate, zoom: Double) {
        guard let lastSize else { return }
        moved = (center, zoom, lastSize)
    }
}
