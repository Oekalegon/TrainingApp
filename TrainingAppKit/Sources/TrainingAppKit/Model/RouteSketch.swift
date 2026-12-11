import CoreGraphics
import Foundation
import GeoCore
import Tracks

/// A route's line without a map under it (IOS-118): where the activity screen has no map blocks for the route, it
/// draws the line alone on its background, rather than saying there is no map. The line is projected as the maps
/// are (Web Mercator), so it has the same shape as on a map, and fitted into the view between the insets.
enum RouteSketch {
    /// The route's segments as lines in a view of `size`, the route centred and as large as fits between the insets
    /// and `margin` from the sides. Empty for a view too small to draw in.
    ///
    /// - Parameters:
    ///   - route: The route.
    ///   - size: The view's size in points.
    ///   - topInset: Points at the top the line stays out of.
    ///   - bottomInset: The same at the bottom.
    ///   - margin: The room left on every side within the insets.
    static func lines(
        of route: Route, in size: CGSize, topInset: Double, bottomInset: Double, margin: Double = 24
    ) -> [[CGPoint]] {
        guard let place = placement(of: route, in: size, topInset: topInset, bottomInset: bottomInset, margin: margin)
        else { return [] }
        let points = route.points.map { place(project($0.coordinate)) }
        let starts = route.segmentStarts + [points.count]
        return zip(starts, starts.dropFirst()).compactMap { start, end in
            start < end ? Array(points[start..<end]) : nil
        }
    }

    /// Where `coordinate` falls on the lines of `route` (IOS-130); `nil` for a view too small to draw in.
    static func point(
        for coordinate: Coordinate, on route: Route, in size: CGSize, topInset: Double, bottomInset: Double,
        margin: Double = 24
    ) -> CGPoint? {
        placement(of: route, in: size, topInset: topInset, bottomInset: bottomInset, margin: margin)?(project(coordinate))
    }

    /// From projected coordinates to points in the view: `route` centred and as large as fits.
    private static func placement(
        of route: Route, in size: CGSize, topInset: Double, bottomInset: Double, margin: Double
    ) -> ((CGPoint) -> CGPoint)? {
        let width = size.width - 2 * margin, height = size.height - topInset - bottomInset - 2 * margin
        guard width > 0, height > 0, !route.points.isEmpty else { return nil }
        let box = CGRect(x: margin, y: topInset + margin, width: width, height: height)
        let projected = route.points.map { project($0.coordinate) }
        let xs = projected.map(\.x), ys = projected.map(\.y)
        let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
        let spanX = maxX - minX, spanY = maxY - minY
        // A route that doesn't go anywhere (a few metres on a track) is drawn as a point in the middle.
        let scale = max(spanX, spanY) > 0
            ? min(spanX > 0 ? box.width / spanX : .infinity, spanY > 0 ? box.height / spanY : .infinity)
            : 0
        let centre = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        return { CGPoint(x: box.midX + ($0.x - centre.x) * scale, y: box.midY + ($0.y - centre.y) * scale) }
    }

    /// Web Mercator in degrees: x grows east, y grows south, as on the screen.
    private static func project(_ coordinate: Coordinate) -> CGPoint {
        let latitude = min(max(coordinate.latitude, -85), 85) * .pi / 180
        return CGPoint(x: coordinate.longitude, y: -log(tan(.pi / 4 + latitude / 2)) * 180 / .pi)
    }
}
