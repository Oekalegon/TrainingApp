import Foundation
import GeoCore
import TrainingCore

/// The rules of the course drawing screen (IOS-162) that need no view: where it looks first and what it says.
enum CourseDrawingPlan {
    /// The symbol of drawing a course, on its buttons.
    static let systemImage = "point.topleft.down.to.point.bottomright.curvepath"

    /// Where to look first: at the course being changed, else at all the maps; `nil` when there is neither.
    ///
    /// - Parameters:
    ///   - points: The points of the course being changed; empty for a new course.
    ///   - mapBounds: The areas of the athlete's maps.
    ///   - viewSize: The size of the map, in points.
    static func view(of points: [Coordinate], mapBounds: [BoundingBox], viewSize: CGSize) -> (center: Coordinate, zoom: Double)? {
        guard let first = points.first else {
            return MapTabPlan.viewOnOpening(position: nil, mapBounds: mapBounds, viewSize: viewSize)
        }
        let box = points.dropFirst().reduce(BoundingBox(south: first.latitude, west: first.longitude, north: first.latitude, east: first.longitude)) {
            BoundingBox(south: min($0.south, $1.latitude), west: min($0.west, $1.longitude), north: max($0.north, $1.latitude), east: max($0.east, $1.longitude))
        }
        // With room round the course for the points at its ends, not closer than a street, and a neighbourhood for one point.
        return (WebMercator.center(of: box), WebMercator.zoom(fitting: box, width: viewSize.width, height: viewSize.height))
    }

    /// "4.2 km".
    static func distanceText(_ meters: Double, in system: DistanceSystem) -> String {
        ActivityDistanceTrack.axisText(meters: meters, in: system)
    }

    /// What a tap does now, under the map.
    static func hint(anchorCount: Int, selected: Int?) -> String {
        if selected != nil { return "Tap the map to move the selected point there, or tap the point again to let it go." }
        return anchorCount == 0 ? "Tap the map where the course starts." : "Tap the map to add a point. Tap a point to select it."
    }

    /// Why a course being drawn has no elevation profile yet.
    static func noElevationText(pointCount: Int) -> String {
        pointCount < 2
            ? "Add two points to see the course's elevation."
            : "There are no heights for part of this course yet."
    }
}
