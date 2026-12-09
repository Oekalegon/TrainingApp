#if os(macOS)
import FeatureStore
import Foundation
import GeoCore
import MapBuilder
import Regions

/// Builds the map blocks on the Mac from OpenStreetMap data (MVP4-106), as GeoMapKit's `build-region` does: downloads the
/// Geofabrik region files the blocks need, then builds the blocks into one block set.
///
/// The region files are kept, unlike on a phone: the Mac has room, and the next blocks of the same region need them
/// again. Geofabrik is asked again for a file once it is a month old. `SourceManager` checks the free space before it
/// downloads, and says so when there isn't enough.
actor GeofabrikMacBuilder: MapBlockBuilding {
    /// The block set: block files and a `manifest.json`, and `empty.json` with the blocks that have no map data.
    let blocksFolder: URL
    /// The downloaded region files and the region index.
    let sourcesFolder: URL
    private static let userAgent = "TrainingApp (Mac)"

    init(blocksFolder: URL, sourcesFolder: URL) {
        self.blocksFolder = blocksFolder
        self.sourcesFolder = sourcesFolder
    }

    /// The folders in the app's Application Support, which is not synced and is the Mac app's own.
    static func app() -> GeofabrikMacBuilder {
        let root = URL.applicationSupportDirectory.appending(path: "Maps", directoryHint: .isDirectory)
        return GeofabrikMacBuilder(
            blocksFolder: root.appending(path: "Blocks", directoryHint: .isDirectory),
            sourcesFolder: root.appending(path: "Sources", directoryHint: .isDirectory)
        )
    }

    private var manifestURL: URL { blocksFolder.appending(path: "manifest.json") }
    private var emptyURL: URL { blocksFolder.appending(path: "empty.json") }

    /// Reads the manifest as `StoreManifest.jsonData()` writes it (dates in ISO 8601).
    func builtTiles() async throws -> Set<TileID> {
        guard FileManager.default.fileExists(atPath: manifestURL.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(StoreManifest.self, from: Data(contentsOf: manifestURL))
        return Set(manifest.blocks.compactMap { TileID(zoom: manifest.blockZoom, x: $0.x, y: $0.y) })
    }

    /// An unreadable file counts as none: those blocks are then only tried once more.
    func emptyTiles() async throws -> Set<TileID> {
        guard let data = try? Data(contentsOf: emptyURL) else { return [] }
        return (try? JSONDecoder().decode(Set<TileID>.self, from: data)) ?? []
    }

    private func addEmpty(_ tiles: Set<TileID>) async throws {
        guard !tiles.isEmpty else { return }
        let all = try await emptyTiles().union(tiles)
        try JSONEncoder().encode(all).write(to: emptyURL, options: .atomic)
    }

    func download(_ tiles: Set<TileID>, progress: @escaping @Sendable (MapBuildProgress) -> Void) async throws {
        _ = try await fetch(tiles, marksEmpty: false, progress: progress)
    }

    func build(_ tiles: Set<TileID>, progress: @escaping @Sendable (MapBuildProgress) -> Void) async throws {
        guard let fetched = try await fetch(tiles, marksEmpty: true, progress: progress) else { return }
        let (area, catalog, downloader) = (fetched.area, fetched.catalog, fetched.downloader)
        try Task.checkCancellation()

        progress(MapBuildProgress(phase: .building, fraction: 0))
        let request = BlockRequest(
            area: area, output: blocksFolder, blockZoom: MapBlockNeeds.blockZoom, jobs: BlockRequest.recommendedJobs(),
            cacheDirectory: sourcesFolder
        )
        let report = try await MapBuilder.buildRegion(
            request, catalog: catalog, downloader: downloader, userAgent: Self.userAgent,
            onProgress: { progress(MapBuildProgress(phase: .building, fraction: $0.fraction)) }
        )
        // A block whose cut held nothing (sea inside a region's outline) is empty too.
        try await addEmpty(Set(report.outcomes.filter { $0.status == .empty }.compactMap {
            TileID(zoom: MapBlockNeeds.blockZoom, x: $0.x, y: $0.y)
        }))
    }

    /// What ``fetch(_:marksEmpty:progress:)`` leaves for the build.
    private struct Fetched {
        let area: BlockRequest.Area
        let catalog: GeofabrikCatalog
        let downloader: URLSessionDownloader
    }

    /// Downloads the region files the blocks need.
    ///
    /// - Parameter marksEmpty: Whether blocks no region file covers are added to ``emptyTiles()``. Only the build
    ///   does: a download ahead of it runs beside another build, which writes the same file.
    /// - Returns: `nil` when none of the blocks has map data.
    private func fetch(
        _ tiles: Set<TileID>, marksEmpty: Bool, progress: @escaping @Sendable (MapBuildProgress) -> Void
    ) async throws -> Fetched? {
        guard !tiles.isEmpty else { return nil }
        try FileManager.default.createDirectory(at: sourcesFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: blocksFolder, withIntermediateDirectories: true)
        let downloader = URLSessionDownloader(userAgent: Self.userAgent)
        let cache = SourceCache(directory: sourcesFolder)
        let catalog = GeofabrikCatalog(directory: sourcesFolder, downloader: downloader)
        let index = try await catalog.index()

        // Blocks no region file covers are never built.
        var buildable = Set<TileID>()
        for tile in tiles {
            let regions = try MapBuilder.requiredRegions(area: .tiles([tile]), blockZoom: MapBlockNeeds.blockZoom, in: index, cache: cache)
            if !regions.isEmpty { buildable.insert(tile) }
        }
        if marksEmpty { try await addEmpty(tiles.subtracting(buildable)) }
        guard !buildable.isEmpty else { return nil }
        let area = BlockRequest.Area.tiles(buildable.sorted { ($0.y, $0.x) < ($1.y, $1.x) })

        let regions = try MapBuilder.requiredRegions(area: area, blockZoom: MapBlockNeeds.blockZoom, in: index, cache: cache)
        let plan = try await SourceManager(cache: cache, downloader: downloader)
            .plan(for: RegionSelection(regions: regions, coveredShare: 1))
        let totals = DownloadTotals(plan: plan)
        progress(MapBuildProgress(phase: .downloading, fraction: totals.fraction))
        _ = try await SourceManager(cache: cache, downloader: downloader).fetch(plan) { region, bytes, _ in
            progress(MapBuildProgress(phase: .downloading, fraction: totals.add(region: region, bytes: bytes)))
        }
        return Fetched(area: area, catalog: catalog, downloader: downloader)
    }
}

/// Adds up the bytes of several region files as they download, for one percentage.
///
/// `@unchecked Sendable`: the downloads report from their own threads, and all state is behind `lock`.
private final class DownloadTotals: @unchecked Sendable {
    private let lock = NSLock()
    private var held: [String: Int64] = [:]
    private let total: Int64?

    init(plan: DownloadPlan) {
        total = plan.hasUnknownSizes ? nil : plan.bytesToDownload
    }

    /// `nil` when a size is unknown; 1 when nothing is to be downloaded.
    var fraction: Double? {
        lock.withLock { Self.fraction(held: held.values.reduce(0, +), total: total) }
    }

    func add(region: String, bytes: Int64) -> Double? {
        lock.withLock {
            held[region] = bytes
            return Self.fraction(held: held.values.reduce(0, +), total: total)
        }
    }

    private static func fraction(held: Int64, total: Int64?) -> Double? {
        guard let total else { return nil }
        guard total > 0 else { return 1 }
        return min(Double(held) / Double(total), 1)
    }
}
#endif
