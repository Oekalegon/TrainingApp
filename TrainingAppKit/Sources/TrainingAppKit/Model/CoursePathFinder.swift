import FeatureStore
import Foundation
import GeoCore
import TrackMatching

/// The way along the paths of the athlete's maps between two points of a course being drawn (IOS-162), with GeoMapKit's
/// `PathRouter`.
///
/// The paths are read from the maps round the two points, with a margin as wide as the distance between them (at least
/// ``minimumMargin``), since the way may go round. The last area read is kept, and a leg that lies within it uses it again:
/// drawing goes on in one area, point after point. Where the maps have no paths (the world overview, a block not yet
/// built), no way is found and the leg is drawn straight.
actor CoursePathFinder {
    private let source: any CellSource
    /// The area read last, and its paths.
    private var cached: (box: BoundingBox, router: PathRouter)?

    /// The least margin round the two points, in metres.
    static let minimumMargin = 1_000.0
    /// The farthest apart two points may be for a way to be looked for, in metres: beyond, the area to read is too large,
    /// and the leg is drawn straight.
    static let longestLeg = 25_000.0

    init(source: any CellSource) {
        self.source = source
    }

    /// The way from `start` to `end`, or `nil` when there is none on the maps, or the two are too far apart.
    func path(from start: Coordinate, to end: Coordinate) -> [Coordinate]? {
        let straight = start.distance(to: end)
        guard straight <= Self.longestLeg else { return nil }
        let box = Self.box(around: start, end, margin: max(Self.minimumMargin, straight))
        let router: PathRouter
        if let cached, Self.box(cached.box, contains: box) {
            router = cached.router
        } else {
            // A larger area than the leg needs, so the next legs fall within it.
            let wider = Self.box(around: start, end, margin: 2 * max(Self.minimumMargin, straight))
            guard let network = try? LineNetwork(source: source, box: wider) else { return nil }
            router = PathRouter(network: network)
            cached = (wider, router)
        }
        return router.path(from: start, to: end)?.coordinates
    }

    /// The box round two places with `margin` metres on every side.
    static func box(around a: Coordinate, _ b: Coordinate, margin: Double) -> BoundingBox {
        let north = margin / 111_320.0
        let middle = (a.latitude + b.latitude) / 2
        let east = margin / (111_320.0 * max(cos(middle * .pi / 180), 0.01))
        return BoundingBox(
            south: min(a.latitude, b.latitude) - north, west: min(a.longitude, b.longitude) - east,
            north: max(a.latitude, b.latitude) + north, east: max(a.longitude, b.longitude) + east)
    }

    static func box(_ outer: BoundingBox, contains inner: BoundingBox) -> Bool {
        outer.south <= inner.south && outer.west <= inner.west && outer.north >= inner.north && outer.east >= inner.east
    }

    /// The path finder for ``CourseDrawing``, off the main actor.
    nonisolated var finder: CourseDrawing.PathFinder {
        { start, end in await self.path(from: start, to: end) }
    }
}
