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
/// again. Geofabrik is asked again for a file once it is a month old.
actor GeofabrikMacBuilder: MapBlockBuilding {
    /// The block set: block files and a `manifest.json`.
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

    func builtTiles() async throws -> Set<TileID> {
        guard FileManager.default.fileExists(atPath: manifestURL.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(StoreManifest.self, from: Data(contentsOf: manifestURL))
        return Set(manifest.blocks.compactMap { TileID(zoom: manifest.blockZoom, x: $0.x, y: $0.y) })
    }

    func build(_ tiles: Set<TileID>, progress: @escaping @Sendable (MapBuildProgress) -> Void) async throws {
        guard !tiles.isEmpty else { return }
        try FileManager.default.createDirectory(at: sourcesFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: blocksFolder, withIntermediateDirectories: true)
        let downloader = URLSessionDownloader(userAgent: Self.userAgent)
        let cache = SourceCache(directory: sourcesFolder)
        let catalog = GeofabrikCatalog(directory: sourcesFolder, downloader: downloader)
        let area = BlockRequest.Area.tiles(tiles.sorted { ($0.y, $0.x) < ($1.y, $1.x) })

        progress(MapBuildProgress(phase: .downloading, fraction: nil))
        let regions = try MapBuilder.requiredRegions(area: area, blockZoom: MapBlockNeeds.blockZoom, in: try await catalog.index(), cache: cache)
        guard !regions.isEmpty else { return }
        let plan = try await SourceManager(cache: cache, downloader: downloader)
            .plan(for: RegionSelection(regions: regions, coveredShare: 1))
        _ = try await SourceManager(cache: cache, downloader: downloader).fetch(plan)
        try Task.checkCancellation()

        progress(MapBuildProgress(phase: .building, fraction: 0))
        let request = BlockRequest(
            area: area, output: blocksFolder, blockZoom: MapBlockNeeds.blockZoom, jobs: BlockRequest.recommendedJobs(),
            cacheDirectory: sourcesFolder
        )
        _ = try await MapBuilder.buildRegion(
            request, catalog: catalog, downloader: downloader, userAgent: Self.userAgent,
            onProgress: { progress(MapBuildProgress(phase: .building, fraction: $0.fraction)) }
        )
    }
}
#endif
