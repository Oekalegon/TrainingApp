import Foundation
import GeoCore

/// What a map of a route shows (MVP4-101): decided from the route's area and the areas the maps cover, so the view model's choice
/// is tested without a map file.
enum RouteMapPlan: Equatable {
    /// A map covers the route (at least in part): where to look and how far to zoom.
    case show(center: Coordinate, zoom: Double)
    /// The route is entirely outside the maps: say so, and don't show the route on the coarse world.
    case outsideMaps

    /// - Parameters:
    ///   - routeBounds: The area of the route.
    ///   - mapBounds: The areas of the maps; empty when none says (then the route is shown).
    ///   - viewSize: The size of the map view in points, for the zoom.
    static func make(routeBounds: BoundingBox, mapBounds: [BoundingBox], viewSize: CGSize) -> RouteMapPlan {
        if !mapBounds.isEmpty, !mapBounds.contains(where: routeBounds.intersects) { return .outsideMaps }
        return .show(center: WebMercator.center(of: routeBounds), zoom: WebMercator.zoom(fitting: routeBounds, width: viewSize.width, height: viewSize.height))
    }
}
