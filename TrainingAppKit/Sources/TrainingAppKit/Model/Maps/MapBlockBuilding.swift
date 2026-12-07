import Foundation
import GeoCore

/// What builds the map blocks on the Mac (MVP4-106): a seam, so ``MacMapsModel`` can be tested without downloading
/// region files or building anything.
protocol MapBlockBuilding: Sendable {
    /// The blocks that are built, as tiles of ``MapBlockNeeds/blockZoom``.
    func builtTiles() async throws -> Set<TileID>

    /// Builds these blocks, downloading the region files they need first.
    ///
    /// - Parameter progress: Called with the part of the whole run that is done, from 0 to 1, and what is being done.
    func build(_ tiles: Set<TileID>, progress: @escaping @Sendable (MapBuildProgress) -> Void) async throws
}

/// How far a build of map blocks is (MVP4-106).
struct MapBuildProgress: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// Downloading the region files from Geofabrik.
        case downloading
        /// Building the blocks.
        case building
    }

    var phase: Phase
    /// The part of the phase that is done, from 0 to 1, or `nil` when it isn't known.
    var fraction: Double?
}
