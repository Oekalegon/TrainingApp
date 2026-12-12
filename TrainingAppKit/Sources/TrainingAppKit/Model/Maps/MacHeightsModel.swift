#if os(macOS)
import Elevation
import Foundation
import GeoCore

/// Where the Mac gets a square degree of the elevation model (IOS-163): a seam, so ``MacHeightsModel`` can be tested
/// without downloading.
protocol ElevationSource: Sendable {
    /// The model's heights in `cell`, or `nil` when the square is all sea and has none.
    func raster(for cell: CopernicusDEM.Cell) async throws -> ElevationRaster?
}

/// The Copernicus DEM's files (IOS-163), downloaded into `Maps/Elevation` and kept there, like the region files: the
/// blocks next to one need the same square again. The squares found to be sea are remembered in `sea.json`.
actor CopernicusElevationSource: ElevationSource {
    let folder: URL
    private let session: URLSession

    init(folder: URL, session: URLSession = .shared) {
        self.folder = folder
        self.session = session
    }

    static func app() -> CopernicusElevationSource {
        CopernicusElevationSource(folder: URL.applicationSupportDirectory.appending(path: "Maps/Elevation", directoryHint: .isDirectory))
    }

    private var seaURL: URL { folder.appending(path: "sea.json") }

    func raster(for cell: CopernicusDEM.Cell) async throws -> ElevationRaster? {
        let file = folder.appending(path: "\(cell.name).tif")
        if !FileManager.default.fileExists(atPath: file.path) {
            if sea().contains(cell) { return nil }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard try await CopernicusDEM.download(cell, to: file, session: session) else {
                try remember(sea: cell)
                return nil
            }
        }
        // Reading a file of some 25 million samples takes a moment: off this actor's thread.
        return try await Task.detached(priority: .utility) { try GeoTIFFElevationReader.read(contentsOf: file) }.value
    }

    private func sea() -> Set<CopernicusDEM.Cell> {
        guard let data = try? Data(contentsOf: seaURL) else { return [] }
        return (try? JSONDecoder().decode(Set<CopernicusDEM.Cell>.self, from: data)) ?? []
    }

    private func remember(sea cell: CopernicusDEM.Cell) throws {
        var all = sea()
        all.insert(cell)
        try JSONEncoder().encode(all.sorted()).write(to: seaURL, options: .atomic)
    }
}

/// The heights of the Mac's map blocks (IOS-163): for every block that is built and has no height grid yet, the
/// squares of the Copernicus DEM it touches are fetched and its grid made, for the iPhone to fetch with the block and
/// for filling in the heights of courses. Runs after each batch of blocks and when the app opens; a block that fails
/// is tried again at the next run.
actor MacHeightsModel {
    private let files: HeightFiles
    private let source: any ElevationSource
    /// A metered connection or little free space stops a run, as it pauses the building of blocks.
    private let conditions: (any MapBuildConditions)?
    private let now: @Sendable () -> Date
    private var isUpdating = false
    private var isUpdateRequested = false
    /// The squares read in this run, the last few: neighbouring blocks share them.
    private var rasters: [(cell: CopernicusDEM.Cell, raster: ElevationRaster?)] = []
    /// How many squares are kept in memory: four files of about 25 million samples are some 400 MB.
    static let rastersKept = 4

    init(
        files: HeightFiles, source: any ElevationSource, conditions: (any MapBuildConditions)? = nil,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.files = files
        self.source = source
        self.conditions = conditions
        self.now = now
    }

    /// The built blocks without a grid, in the order given.
    func missing(among built: [TileID]) -> [TileID] {
        let here = Set(files.list().map(\.place))
        return built.filter { !here.contains(MapBlockPlace(x: $0.x, y: $0.y)) }
    }

    /// Makes the grids of the built blocks that have none.
    ///
    /// - Parameters:
    ///   - built: The blocks that are built, those wanted first first.
    ///   - made: Called after each grid that was made, so the courses there get their heights.
    ///   - progress: Called before each grid with how far the run is, and with `nil` when the run ends, paused or not
    ///     (IOS-165, for the status bar). A call while a run is going on leaves it to that run.
    /// - Returns: The number of grids made.
    @discardableResult
    func update(
        built: [TileID], made: (@Sendable () async -> Void)? = nil,
        progress: (@Sendable (HeightsProgress?) async -> Void)? = nil
    ) async -> Int {
        guard !isUpdating else {
            isUpdateRequested = true
            return 0
        }
        isUpdating = true
        defer {
            isUpdating = false
            rasters = []
        }
        let count = await run(built: built, made: made, progress: progress)
        await progress?(nil)
        return count
    }

    private func run(
        built: [TileID], made: (@Sendable () async -> Void)?, progress: (@Sendable (HeightsProgress?) async -> Void)?
    ) async -> Int {
        var count = 0
        var failed = Set<TileID>()
        repeat {
            isUpdateRequested = false
            let tiles = missing(among: built).filter { !failed.contains($0) }
            for (index, tile) in tiles.enumerated() {
                if Task.isCancelled { return count }
                // The next run, after the pause of the blocks, goes on.
                if await conditions?.pauseReason() != nil { return count }
                await progress?(HeightsProgress(made: index, total: tiles.count))
                do {
                    try await make(tile)
                    count += 1
                    await made?()
                } catch {
                    failed.insert(tile)
                }
            }
        } while isUpdateRequested
        return count
    }

    private func make(_ tile: TileID) async throws {
        let box = BoundingBox(
            south: tile.southEast.latitude, west: tile.northWest.longitude,
            north: tile.northWest.latitude, east: tile.southEast.longitude)
        var found: [ElevationRaster] = []
        for cell in CopernicusDEM.cells(covering: box) {
            if let raster = try await raster(for: cell) { found.append(raster) }
        }
        let grid = await Task.detached(priority: .utility) { HeightGrid.make(box: box, rasters: found) }.value
        try files.write(grid, x: tile.x, y: tile.y, made: now())
    }

    private func raster(for cell: CopernicusDEM.Cell) async throws -> ElevationRaster? {
        if let kept = rasters.first(where: { $0.cell == cell }) { return kept.raster }
        let raster = try await source.raster(for: cell)
        rasters.append((cell, raster))
        if rasters.count > Self.rastersKept { rasters.removeFirst() }
        return raster
    }
}
#endif
