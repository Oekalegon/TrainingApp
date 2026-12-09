import Foundation
import GeoCore

/// What builds the map blocks on the Mac (MVP4-106): a seam, so ``MacMapsModel`` can be tested without downloading
/// region files or building anything.
protocol MapBlockBuilding: Sendable {
    /// The blocks that are built, as tiles of ``MapBlockNeeds/blockZoom``.
    func builtTiles() async throws -> Set<TileID>

    /// The blocks found to have no map data (open sea, a ferry's crossing): no region file covers them, so they are
    /// never built, and are remembered so that they aren't tried again at every update.
    func emptyTiles() async throws -> Set<TileID>

    /// Builds these blocks, downloading the region files they need first. Blocks without map data are added to
    /// ``emptyTiles()``.
    ///
    /// - Parameter progress: Called with what is being done and the part of it that is done.
    func build(_ tiles: Set<TileID>, progress: @escaping @Sendable (MapBuildProgress) -> Void) async throws

    /// Downloads the region files these blocks need and builds nothing, so that a later ``build(_:progress:)`` of them
    /// finds them there (MVP4-107): the next batch's files download while a batch builds. Files that are there and
    /// recent enough are not downloaded again.
    func download(_ tiles: Set<TileID>, progress: @escaping @Sendable (MapBuildProgress) -> Void) async throws
}

/// What may hold the building of map blocks back (MVP4-107): a metered connection, too little free disk space. A seam,
/// so ``MacMapsModel`` can be tested without them.
protocol MapBuildConditions: Sendable {
    /// Why no batch should start now, in words for the status bar; `nil` when one may.
    func pauseReason() async -> String?
}

/// Which of the blocks to build are being built (MVP4-107, part d).
struct MapBuildBatch: Equatable, Sendable {
    /// The number of the batch's first block among all that are to be built, from 1.
    var first: Int
    var count: Int
    /// All blocks of this run: those built or tried, and those still to come.
    var total: Int
    /// The blocks of this run that couldn't be built so far, in batches that failed.
    var failed = 0

    /// The blocks, for the status bar: "3 map blocks", or "map blocks 5–8 of 30" when there are more than these.
    var text: String {
        if count == total { return count == 1 ? "1 map block" : "\(count) map blocks" }
        return count == 1 ? "map block \(first) of \(total)" : "map blocks \(first)–\(first + count - 1) of \(total)"
    }

    /// The blocks that failed so far, after the progress in the status bar: " (4 couldn't be built)", or nothing.
    var failedText: String { Self.failedText(failed) }

    /// " (4 couldn't be built)" after a status, or nothing for none.
    static func failedText(_ failed: Int) -> String {
        failed == 0 ? "" : " (\(failed) couldn't be built)"
    }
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
