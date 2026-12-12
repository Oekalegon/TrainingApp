import Foundation
import GeoCore
import TrainingCore

/// A block of the map grid by its column and row at ``MapBlockNeeds/blockZoom``, as the iPhone names it to the Mac.
struct MapBlockPlace: Codable, Hashable, Sendable {
    let x: Int
    let y: Int
}

/// The map blocks the iPhone has missed (MVP4-107): noted when a workout is opened whose map isn't here, kept across
/// launches, and asked of the Mac the next time the two connect. The Mac builds those before the rest, and the iPhone
/// fetches them first.
///
/// A block stays on the list until it is among the blocks fetched from the Mac. One the Mac has no map data for, at
/// sea, stays on it too; asking again costs nothing.
actor WantedMapBlocks {
    /// The one list of the app: the activity sheet notes in it and the link reads it.
    static let app = WantedMapBlocks(file: BuiltMaps.root.appendingPathComponent("wanted.json"), maps: .app)

    private let file: URL
    private let maps: MacMapBlocks
    /// The courses noted in this run, with their last change: blocks fetched since stay off the list.
    private var notedCourses: [UUID: Date] = [:]

    init(file: URL, maps: MacMapBlocks) {
        self.file = file
        self.maps = maps
    }

    /// Remembers the blocks the route needs that haven't come from the Mac.
    func note(_ route: ActivityRoute) {
        note(tiles: MapBlockNeeds.tiles(for: [route]))
    }

    /// Remembers the blocks that haven't come from the Mac: of a route, or of a course (IOS-160).
    ///
    /// - Returns: Whether a block was added to the list, so that the Mac is worth asking at once.
    @discardableResult
    func note(tiles: Set<TileID>) -> Bool {
        let needed = tiles.map { MapBlockPlace(x: $0.x, y: $0.y) }
        let stored = stored()
        let missing = stored.union(needed).subtracting(fetched())
        if missing != stored { save(missing) }
        return !missing.subtracting(stored).isEmpty
    }

    /// Remembers the blocks of every course (IOS-160): a course is somewhere the athlete means to run, so its map is
    /// wanted before they get there. A course is read, with `read`, only when it changed since it was last noted.
    func note(courses: [CourseSummary], read: @Sendable (UUID) async throws -> Course?) async throws {
        var tiles = Set<TileID>()
        for summary in courses where notedCourses[summary.id] != summary.modifiedAt {
            guard let course = try await read(summary.id) else { continue }
            tiles.formUnion(MapBlockNeeds.tiles(for: course))
            notedCourses[summary.id] = summary.modifiedAt
        }
        if !tiles.isEmpty { note(tiles: tiles) }
    }

    /// The blocks still missing, in a fixed order.
    func blocks() -> [MapBlockPlace] {
        let stored = stored()
        let missing = stored.subtracting(fetched())
        if missing != stored { save(missing) }
        return missing.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    private func fetched() -> Set<MapBlockPlace> {
        Set(maps.manifest()?.blocks.map { MapBlockPlace(x: $0.x, y: $0.y) } ?? [])
    }

    private func stored() -> Set<MapBlockPlace> {
        guard let data = try? Data(contentsOf: file),
              let places = try? JSONDecoder().decode([MapBlockPlace].self, from: data) else { return [] }
        return Set(places)
    }

    /// A list that can't be written is only forgotten: opening the workout again notes it again.
    private func save(_ places: Set<MapBlockPlace>) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Array(places)).write(to: file, options: .atomic)
    }
}
