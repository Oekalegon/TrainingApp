import Foundation
import GeoCore

/// What a map of a route shows (MVP4-101): decided from the route's area and the areas the maps cover, so the view model's choice
/// is tested without a map file.
enum RouteMapPlan: Equatable {
    /// A map covers the route (at least in part): where to look and how far to zoom.
    case show(center: Coordinate, zoom: Double)
    /// The route is entirely outside the maps: say so, and don't show the route on the coarse world.
    case outsideMaps

    /// The part of the view the route may take up.
    static let fill = 0.85
    static let closestZoom = 16.0

    /// - Parameters:
    ///   - routeBounds: The area of the route.
    ///   - mapBounds: The areas of the maps; empty when none says (then the route is shown).
    ///   - viewSize: The size of the map view in points, for the zoom.
    ///   - topInset: Points at the top of the view the route stays out of.
    ///   - bottomInset: The same at the bottom, where the activity sheet puts the name over the map (MVP4-109).
    static func make(
        routeBounds: BoundingBox, mapBounds: [BoundingBox], viewSize: CGSize, topInset: Double = 0, bottomInset: Double = 0
    ) -> RouteMapPlan {
        if !mapBounds.isEmpty, !mapBounds.contains(where: routeBounds.intersects) { return .outsideMaps }
        // Room round the route, so its ends aren't on the edge, and no closer than a few streets for a very short one.
        let freeHeight = viewSize.height - topInset - bottomInset
        // No padding from the kit on top of `fill`: together they left the route in little more than half the view.
        let fitting = WebMercator.zoom(fitting: routeBounds, width: viewSize.width * fill, height: freeHeight * fill, padding: 0)
        let zoom = min(fitting, closestZoom)
        // The route's middle goes in the middle of the free part, so the view looks that much further south (or north).
        let center = WebMercator.center(of: routeBounds)
        let shift = (bottomInset - topInset) / 2 / (WebMercator.tileSize * pow(2, zoom))
        let latitude = WebMercator.latitude(y: WebMercator.y(latitude: center.latitude) + shift)
        return .show(center: Coordinate(latitude: latitude, longitude: center.longitude), zoom: zoom)
    }
}
