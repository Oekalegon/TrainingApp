import Foundation
import GeoCore

/// Where the Map tab looks (MVP4-101), decided from the athlete's position and the area the map covers, so the rules are tested
/// without a view or a map file.
enum MapTabPlan {
    /// How far to zoom in on the athlete's position: a neighbourhood.
    static let positionZoom = 14.0

    /// Where to look when a map has just been opened: at the athlete when they are on the map, else at the whole map.
    ///
    /// - Parameters:
    ///   - position: The athlete's position, or `nil` when it isn't known yet.
    ///   - mapBounds: The area the map covers, or `nil` when the map doesn't say (then the position is tried).
    ///   - viewSize: The size of the map view in points, for fitting the whole map.
    /// - Returns: The centre and zoom, or `nil` when there is nothing to move to (no position on the map, and a map that gives no area).
    static func viewOnOpening(position: Coordinate?, mapBounds: BoundingBox?, viewSize: CGSize) -> (center: Coordinate, zoom: Double)? {
        if let position, covers(mapBounds, position) { return (position, positionZoom) }
        if let mapBounds {
            return (WebMercator.center(of: mapBounds), WebMercator.zoom(fitting: mapBounds, width: viewSize.width, height: viewSize.height))
        }
        return nil
    }

    /// Where to look when the first position is found, or `nil` when the map should stay where it is: the position is not on the map,
    /// so moving there would show an empty view.
    ///
    /// - Parameters:
    ///   - found: The position.
    ///   - mapBounds: The area the map covers, or `nil` when no map is open or it doesn't say.
    ///   - zoom: The zoom now: it is kept when it is already closer than a neighbourhood.
    static func viewOnFirstFix(found: Coordinate, mapBounds: BoundingBox?, zoom: Double) -> (center: Coordinate, zoom: Double)? {
        covers(mapBounds, found) ? (found, max(zoom, positionZoom)) : nil
    }

    /// Where to look when the first position is found and there is no map, only the world overview: at the position, as far in as the
    /// overview draws, or closer if the athlete has zoomed in already.
    static func viewOnFirstFixWithoutMap(found: Coordinate, zoom: Double) -> (center: Coordinate, zoom: Double) {
        (found, max(zoom, WorldOverview.positionZoom))
    }

    /// Whether an area can be framed for a download: only over a map that is drawn, so not while the selected map can't be opened
    /// (an error takes the map's place), and not without a map and without the world overview.
    static func offersAreaSelection(hasOpenMap: Bool, hasError: Bool, hasOverview: Bool) -> Bool {
        !hasError && (hasOpenMap || hasOverview)
    }

    /// Whether a map covers a position (a map that doesn't say what it covers is tried).
    static func covers(_ mapBounds: BoundingBox?, _ position: Coordinate) -> Bool {
        mapBounds?.contains(position) ?? true
    }
}
