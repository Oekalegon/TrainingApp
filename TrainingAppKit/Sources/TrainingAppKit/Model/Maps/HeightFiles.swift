import Elevation
import Foundation
import GeoCore

/// One map block's height grid (IOS-163), as listed: which block, how large, and when the Mac made it, so that a grid
/// made again is fetched again.
struct HeightFile: Codable, Hashable, Sendable {
    /// The block's column and row at ``MapBlockNeeds/blockZoom``.
    var x: Int
    var y: Int
    var bytes: Int64
    var made: Date

    var place: MapBlockPlace { MapBlockPlace(x: x, y: y) }
    var tile: TileID? { TileID(zoom: MapBlockNeeds.blockZoom, x: x, y: y) }
}

/// The height grids of the map blocks (IOS-163), one file per block, in `Maps/Heights` of the app's own storage on
/// both devices: made by the Mac from the Copernicus DEM (``MacHeightsModel``), fetched from it by the iPhone. A
/// `heights.json` lists the files that are whole.
struct HeightFiles: Sendable {
    let folder: URL

    /// `Maps/Heights` beside the maps, on the iPhone and the Mac alike.
    static var app: HeightFiles {
        HeightFiles(folder: URL.applicationSupportDirectory.appending(path: "Maps/Heights", directoryHint: .isDirectory))
    }

    private var manifestURL: URL { folder.appending(path: "heights.json") }

    /// The grids that are here.
    func list() -> [HeightFile] {
        guard let data = try? Data(contentsOf: manifestURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([HeightFile].self, from: data)) ?? []
    }

    /// The file of a block's grid. The name comes from the numbers alone, never from a name sent over the link.
    func url(x: Int, y: Int) -> URL { folder.appending(path: "\(x)-\(y).gmkh") }

    /// The grids of `mac` that are not here, or that the Mac made again since, of the blocks in `blocks`: a grid is
    /// fetched only with its block.
    func missing(from mac: [HeightFile], blocks: Set<MapBlockPlace>) -> [HeightFile] {
        let here = Set(list())
        return mac.filter { blocks.contains($0.place) && !here.contains($0) }
    }

    /// Writes a grid the Mac made.
    func write(_ grid: HeightGrid, x: Int, y: Int, made: Date) throws {
        let data = try grid.encoded()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url(x: x, y: y), options: .atomic)
        try record(HeightFile(x: x, y: y, bytes: Int64(data.count), made: made))
    }

    /// Takes a grid that arrived whole into the folder, once it reads as one.
    ///
    /// - Throws: `HeightGrid.ReadError` when it isn't a grid, or what moving it throws.
    func add(_ file: HeightFile, from incoming: URL) throws {
        _ = try HeightGrid(data: Data(contentsOf: incoming))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = url(x: file.x, y: file.y)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: incoming, to: target)
        try record(file)
    }

    /// An empty file to receive a grid into, in the same volume.
    func incomingFile() throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "incoming-\(UUID().uuidString)")
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    /// The grid of a block, or `nil` when it isn't here or can't be read.
    func grid(x: Int, y: Int) -> HeightGrid? {
        guard list().contains(where: { $0.x == x && $0.y == y }),
              let data = try? Data(contentsOf: url(x: x, y: y)) else { return nil }
        return try? HeightGrid(data: data)
    }

    private func record(_ file: HeightFile) throws {
        var files = list().filter { $0.x != file.x || $0.y != file.y }
        files.append(file)
        files.sort { ($0.y, $0.x) < ($1.y, $1.x) }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(files).write(to: manifestURL, options: .atomic)
    }
}

/// Heights of places from the grids of the blocks they lie in (IOS-163): a grid is read once, when a place in its
/// block is first asked for. For filling in a course's heights and the climb of a course being drawn.
actor HeightLookup {
    /// The grids in `Maps/Heights`, for every screen: one set of grids read, and one ``reload()`` when new ones come.
    static let app = HeightLookup(files: .app)

    private let files: HeightFiles
    /// The grids read, by block; `nil` for a block without one here.
    private var grids: [MapBlockPlace: HeightGrid?] = [:]

    init(files: HeightFiles) {
        self.files = files
    }

    /// The height at `coordinate` in metres, or `nil` where no grid is here.
    func height(at coordinate: Coordinate) -> Double? {
        guard let tile = TileID.containing(coordinate, zoom: MapBlockNeeds.blockZoom) else { return nil }
        let place = MapBlockPlace(x: tile.x, y: tile.y)
        if grids[place] == nil { grids[place] = .some(files.grid(x: tile.x, y: tile.y)) }
        return grids[place]??.height(at: coordinate)
    }

    /// Forgets the grids read, after new ones arrived.
    func reload() {
        grids = [:]
    }
}
