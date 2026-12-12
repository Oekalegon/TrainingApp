import Foundation
import GeoCore
import TrainingCore

/// Which map blocks the athlete's routes need (MVP4-106): every block within ``margin`` of a route, and the holes those
/// blocks enclose (MVP4-108). With only the blocks a route passes through, a route near a block's edge had a map that
/// stopped in a straight line next to it.
///
/// The blocks are tiles of ``blockZoom``, about 48 km wide in the Netherlands (decided 2026-12-07): small enough to send
/// to the iPhone (roughly 15 to 125 MB round Utrecht, a quarter of GeoMapKit's default of zoom 8), large enough that the
/// Mac doesn't build hundreds of them.
enum MapBlockNeeds {
    /// The zoom of the block grid.
    static let blockZoom = 9

    /// How far round a route the map reaches, at least, in metres (decided 2026-12-08). With blocks of 48 km this adds
    /// a neighbouring block only for the routes near an edge: an estimate, not measured on a real history, is about
    /// twice as many blocks as the routes pass through.
    static let margin = 10_000.0

    /// The largest hole that is filled, in blocks. A larger area that is enclosed, inside a very long round tour, is not
    /// a gap in the map but a place the athlete hasn't been.
    static let largestHole = 9

    /// The blocks within ``margin`` of the routes. A point with an invalid coordinate is passed over, and so is one
    /// beyond the latitudes the tile grid covers.
    static func tiles(for routes: some Sequence<ActivityRoute>) -> Set<TileID> {
        tiles(along: routes.map { $0.points.filter(\.hasValidCoordinate).map { ($0.latitude, $0.longitude) } })
    }

    /// The blocks within ``margin`` of a course (IOS-160), as of a route: a course is run where it lies.
    static func tiles(for course: Course) -> Set<TileID> {
        tiles(along: [course.points.filter(\.hasValidCoordinate).map { ($0.latitude, $0.longitude) }])
    }

    /// The blocks within ``margin`` of the lines, given as their points' latitudes and longitudes, all valid.
    private static func tiles(along lines: [[(latitude: Double, longitude: Double)]]) -> Set<TileID> {
        // A degree of latitude, and of longitude at the equator, in metres.
        let degree = 111_320.0
        let columns = 1 << blockZoom
        let north = margin / degree
        var tiles = Set<TileID>()
        for line in lines {
            for point in line where abs(point.latitude) <= TileID.maximumLatitude {
                let east = margin / (degree * cos(point.latitude * .pi / 180))
                // The corners of the square of `margin` round the point, and every tile between them.
                guard let first = TileID.containing(
                    Coordinate(latitude: point.latitude + north, longitude: point.longitude - east), zoom: blockZoom),
                    let last = TileID.containing(
                        Coordinate(latitude: point.latitude - north, longitude: point.longitude + east), zoom: blockZoom)
                else { continue }
                // Across the antimeridian the last column is the lower number.
                let width = (last.x - first.x + columns) % columns
                for step in 0...width {
                    for y in first.y...last.y {
                        if let tile = TileID(zoom: blockZoom, x: (first.x + step) % columns, y: y) { tiles.insert(tile) }
                    }
                }
            }
        }
        return tiles
    }

    /// The tiles with the holes in them filled: the tiles and every one of ``holes(in:)``.
    static func fillingHoles(in tiles: Set<TileID>) -> Set<TileID> {
        holes(in: tiles).reduce(into: tiles) { $0.formUnion($1) }
    }

    /// The holes in the tiles: areas of tiles that are not in the set, joined to each other along their sides, at most
    /// ``largestHole`` of them, with tiles of the set all round. Taken over all routes together, because several routes
    /// can enclose a hole that none of them does alone. Each hole is returned on its own, so it can be built along with
    /// the tiles round it.
    static func holes(in tiles: Set<TileID>) -> [Set<TileID>] {
        var holes: [Set<TileID>] = []
        // Tiles already found to be part of a hole or of an open area.
        var seen = Set<TileID>()
        for tile in tiles {
            for start in neighbours(of: tile) where !tiles.contains(start) && !seen.contains(start) {
                var area: Set<TileID> = [start]
                var toVisit = [start]
                var isHole = true
                while isHole, let next = toVisit.popLast() {
                    let around = neighbours(of: next)
                    // A tile at the top or bottom of the world is enclosed by nothing on that side.
                    if around.count < 4 { isHole = false }
                    for neighbour in around where !tiles.contains(neighbour) && !area.contains(neighbour) {
                        area.insert(neighbour)
                        toVisit.append(neighbour)
                    }
                    if area.count > largestHole || seen.contains(next) { isHole = false }
                }
                if isHole { holes.append(area) }
                seen.formUnion(area)
            }
        }
        return holes
    }

    /// The tiles along the four sides, round the world east and west.
    static func neighbours(of tile: TileID) -> [TileID] {
        let columns = 1 << tile.zoom
        return [(-1, 0), (1, 0), (0, -1), (0, 1)].compactMap { dx, dy in
            TileID(zoom: tile.zoom, x: (tile.x + dx + columns) % columns, y: tile.y + dy)
        }
    }
}
