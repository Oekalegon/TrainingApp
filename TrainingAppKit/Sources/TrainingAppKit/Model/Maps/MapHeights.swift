import Elevation
import Foundation
import GeoCore
import Synchronization

/// The height grids of the map blocks as the maps' heights (IOS-165): hill shading and contour lines on every map, from the grids in
/// `Maps/Heights` (IOS-163).
///
/// A map asks once for every frame it draws, off the main thread. The grids it read are kept, reduced as asked (a whole region zoomed
/// out needs a sixteenth of each grid or less), up to ``limit`` bytes, the least recently used going first; a block without a grid is
/// remembered too, so a frame doesn't look for its file again. ``reload()`` forgets it all when grids arrive or are made.
final class MapHeights: HeightSource {
    /// The grids in `Maps/Heights`, for every map of the app.
    static let app = MapHeights(files: .app)

    /// The most bytes of grids kept: about six full blocks, or many reduced ones.
    let limit: Int
    private let files: HeightFiles
    private let cache = Mutex(Cache())

    private struct Key: Hashable {
        let x: Int
        let y: Int
        let reduction: Int
    }

    private struct Cache {
        var grids: [Key: HeightGrid] = [:]
        /// Least recently used first.
        var order: [Key] = []
        var bytes = 0
        /// Blocks without a grid here.
        var absent: Set<MapBlockPlace> = []

        mutating func take(_ key: Key) -> HeightGrid? {
            guard let grid = grids[key] else { return nil }
            order.removeAll { $0 == key }
            order.append(key)
            return grid
        }

        mutating func keep(_ grid: HeightGrid, for key: Key, limit: Int) {
            guard grids[key] == nil else { return }
            grids[key] = grid
            order.append(key)
            bytes += grid.rows * grid.columns * 2
            while bytes > limit, order.count > 1, let oldest = order.first {
                order.removeFirst()
                if let dropped = grids.removeValue(forKey: oldest) { bytes -= dropped.rows * dropped.columns * 2 }
            }
        }
    }

    init(files: HeightFiles, limit: Int = 48_000_000) {
        self.files = files
        self.limit = limit
    }

    func grids(covering box: BoundingBox, reduction: Int) -> [HeightGrid] {
        let zoom = MapBlockNeeds.blockZoom
        guard let northWest = TileID.containing(Coordinate(latitude: box.north, longitude: box.west), zoom: zoom),
            let southEast = TileID.containing(Coordinate(latitude: box.south, longitude: box.east), zoom: zoom)
        else { return [] }
        var result: [HeightGrid] = []
        for y in northWest.y...max(northWest.y, southEast.y) {
            for x in northWest.x...max(northWest.x, southEast.x) {
                if let grid = grid(x: x, y: y, reduction: reduction) { result.append(grid) }
            }
        }
        return result
    }

    /// Forgets the grids read, after new ones arrived or were made.
    func reload() {
        cache.withLock { $0 = Cache() }
    }

    /// A block's grid, reduced; read from its file and reduced once, outside the lock, so two maps don't wait on each other's reading.
    private func grid(x: Int, y: Int, reduction: Int) -> HeightGrid? {
        let key = Key(x: x, y: y, reduction: reduction)
        let place = MapBlockPlace(x: x, y: y)
        if let known = cache.withLock({ cache -> HeightGrid?? in
            if cache.absent.contains(place) { return .some(nil) }
            return cache.take(key).map { .some($0) }
        }) {
            return known
        }
        let full = cache.withLock { $0.take(Key(x: x, y: y, reduction: 1)) } ?? files.grid(x: x, y: y)
        guard let full else {
            cache.withLock { _ = $0.absent.insert(place) }
            return nil
        }
        let grid = reduction > 1 ? full.reduced(by: reduction) : full
        cache.withLock { $0.keep(grid, for: key, limit: limit) }
        return grid
    }
}
