import Foundation
import GeoCore
import TrainingCore

/// Which map blocks the athlete's routes need (MVP4-106): every block a route passes through.
///
/// The blocks are tiles of ``blockZoom``, about 40 km wide (decided 2026-12-07): small enough to send to the iPhone
/// (roughly 15 to 125 MB round Utrecht, a quarter of GeoMapKit's default of zoom 8), large enough that the Mac
/// doesn't build hundreds of them.
enum MapBlockNeeds {
    /// The zoom of the block grid.
    static let blockZoom = 9

    /// The blocks the routes pass through. A point with an invalid coordinate, or beyond the latitudes the tile grid
    /// covers, is passed over.
    static func tiles(for routes: some Sequence<ActivityRoute>) -> Set<TileID> {
        var tiles = Set<TileID>()
        for route in routes {
            for point in route.points where point.hasValidCoordinate {
                let coordinate = Coordinate(latitude: point.latitude, longitude: point.longitude)
                if let tile = TileID.containing(coordinate, zoom: blockZoom) { tiles.insert(tile) }
            }
        }
        return tiles
    }
}
