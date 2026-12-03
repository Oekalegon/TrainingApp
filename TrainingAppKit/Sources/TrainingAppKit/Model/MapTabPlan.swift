import Foundation
import GeoCore

/// Where the Map tab looks (MVP4-101), decided from the athlete's position and the areas the maps cover, so the rules are tested
/// without a view or a map file.
enum MapTabPlan {
    /// How far to zoom in on the athlete's position: a neighbourhood.
    static let positionZoom = 14.0

    /// Where to look when the maps have just been opened: at the athlete, else at all their maps.
    ///
    /// - Parameters:
    ///   - position: The athlete's position, or `nil` when it isn't known yet.
    ///   - mapBounds: The areas of the maps.
    ///   - viewSize: The size of the map view in points, for fitting the maps.
    /// - Returns: The centre and zoom, or `nil` when there is nothing to move to (no position and no area).
    static func viewOnOpening(position: Coordinate?, mapBounds: [BoundingBox], viewSize: CGSize) -> (center: Coordinate, zoom: Double)? {
        if let position { return (position, zoom(at: position, mapBounds: mapBounds)) }
        guard let first = mapBounds.first else { return nil }
        let all = mapBounds.dropFirst().reduce(first) {
            BoundingBox(south: min($0.south, $1.south), west: min($0.west, $1.west), north: max($0.north, $1.north), east: max($0.east, $1.east))
        }
        return (WebMercator.center(of: all), WebMercator.zoom(fitting: all, width: viewSize.width, height: viewSize.height))
    }

    /// Where to look when a position is first found or asked for: at it, as far in as there is something to see, or closer if the
    /// athlete has zoomed in already.
    static func view(at found: Coordinate, mapBounds: [BoundingBox], zoom current: Double) -> (center: Coordinate, zoom: Double) {
        (found, max(current, zoom(at: found, mapBounds: mapBounds)))
    }

    /// A neighbourhood where a map covers the position, and as far in as the world overview draws where none does.
    private static func zoom(at position: Coordinate, mapBounds: [BoundingBox]) -> Double {
        mapBounds.contains { $0.contains(position) } ? positionZoom : WorldOverview.positionZoom
    }
}
