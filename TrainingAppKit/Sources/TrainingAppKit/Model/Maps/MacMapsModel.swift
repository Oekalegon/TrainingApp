import Foundation
import GeoCore
import Observation
import TrainingCore

/// Keeps the Mac's map blocks up with the athlete's routes (MVP4-106): works out which blocks the routes received
/// from the iPhone need, and builds the ones that are missing, by itself, while the app is open (decided 2026-12-07).
/// The iPhone then fetches them over the direct link.
///
/// It builds a few blocks at a time, those the iPhone asked for first (MVP4-107), then those of the newest workouts
/// (MVP4-107, part d): the region files of a batch are
/// downloaded and its blocks built before the next are asked for, so maps appear while the rest are still to come,
/// instead of all at the end of hours of downloading.
@Observable
@MainActor
final class MacMapsModel {
    /// What the model is doing, for the calendar's status bar.
    enum Status: Equatable {
        case idle
        case building(MapBuildBatch, progress: MapBuildProgress)
        case failed(String)
    }

    /// The blocks built at once: few enough that the first maps come soon, enough to build side by side. GeoMapKit's
    /// `BlockRequest.recommendedJobs()` builds at most four blocks at once, so a larger batch wouldn't build faster.
    static let batchSize = 4
    /// Failed batches in a row after which the rest is left for later: without a network every batch fails.
    static let failuresBeforeGivingUp = 2

    private(set) var status = Status.idle
    /// The blocks that are built.
    private(set) var builtCount = 0
    private let routes: any RouteStore
    private let builder: any MapBlockBuilding
    /// The blocks each route needs and when it was run, by activity id: a route is read once, not at every update.
    private var needsByActivity: [UUID: (tiles: Set<TileID>, date: Date)] = [:]
    /// The blocks the iPhone asked for. Not kept: the iPhone asks again until it has them.
    private var requested = Set<TileID>()
    private var isUpdating = false
    /// Routes arrived while a build ran: look again before ending, unless the run gives up after failures.
    private var isUpdateRequested = false

    init(routes: any RouteStore, builder: any MapBlockBuilding) {
        self.routes = routes
        self.builder = builder
    }

    /// Puts blocks the iPhone missed at the front of the line (MVP4-107), whether or not a route here needs them.
    /// A build that runs takes them as its next batch; ``update()`` starts one otherwise.
    func request(_ tiles: Set<TileID>) {
        requested.formUnion(tiles)
    }

    /// The blocks the stored routes need, and those asked for, that are neither built nor known to have no map data:
    /// the asked-for ones first, then those of the newest routes. A hole between blocks (MVP4-108) goes with the newest
    /// of the blocks round it, so a gap in the map of a recent workout is filled along with it, not after the whole
    /// history. Reads only the routes it hasn't read before; a route that was removed stops counting.
    func missingTiles() async throws -> [TileID] {
        let ids = try await routes.activityIDsWithRoute()
        needsByActivity = needsByActivity.filter { ids.contains($0.key) }
        for id in ids where needsByActivity[id] == nil {
            if let route = try await routes.route(activityID: id) {
                // Off the main actor: years of routes are millions of points.
                let tiles = await Task.detached { MapBlockNeeds.tiles(for: [route]) }.value
                needsByActivity[id] = (tiles, route.points.first?.timestamp ?? .distantPast)
            }
        }
        var newest: [TileID: Date] = [:]
        for need in needsByActivity.values {
            for tile in need.tiles { newest[tile] = max(newest[tile] ?? .distantPast, need.date) }
        }
        var needed = Set(newest.keys)
        for hole in MapBlockNeeds.holes(in: needed) {
            let round = hole.flatMap(MapBlockNeeds.neighbours(of:)).compactMap { newest[$0] }.max() ?? .distantPast
            for tile in hole { newest[tile] = round }
            needed.formUnion(hole)
        }
        needed.formUnion(requested)
        let built = try await builder.builtTiles()
        builtCount = built.count
        return needed.subtracting(built).subtracting(try await builder.emptyTiles()).sorted {
            if requested.contains($0) != requested.contains($1) { return requested.contains($0) }
            let first = newest[$0] ?? .distantPast, second = newest[$1] ?? .distantPast
            return first != second ? first > second : ($0.y, $0.x) < ($1.y, $1.x)
        }
    }

    /// Builds the missing blocks, batch by batch. Called when the app opens and when routes came in; the list is made
    /// anew before each batch, so a workout that arrives during a long build is next in line.
    ///
    /// A batch that fails doesn't stop the ones after it, and each block is tried once in a call; the status bar says
    /// how many couldn't be built while the rest goes on. After ``failuresBeforeGivingUp`` failed batches in a row (no
    /// network, say) the run ends, and so does a request for routes that came in meanwhile: their blocks wait for the
    /// next call, at the next routes or the next opening, which also tries the failed ones again.
    func update() async {
        guard !isUpdating else {
            isUpdateRequested = true
            return
        }
        isUpdating = true
        defer { isUpdating = false }
        var tried = Set<TileID>()
        var failure: String?
        var failedCount = 0
        var failuresInARow = 0
        while failuresInARow < Self.failuresBeforeGivingUp {
            isUpdateRequested = false
            var batch = Set<TileID>()
            do {
                let missing = try await missingTiles().filter { !tried.contains($0) }
                guard !missing.isEmpty else {
                    if isUpdateRequested { continue }
                    break
                }
                batch = Set(missing.prefix(Self.batchSize))
                let place = MapBuildBatch(
                    first: tried.count + 1, count: batch.count, total: tried.count + missing.count, failed: failedCount)
                tried.formUnion(batch)
                status = .building(place, progress: MapBuildProgress(phase: .downloading, fraction: nil))
                try await builder.build(batch) { [weak self] progress in
                    Task { @MainActor in self?.show(progress, of: place) }
                }
                builtCount = try await builder.builtTiles().count
                failuresInARow = 0
            } catch is CancellationError {
                status = .idle
                return
            } catch {
                failure = "The maps couldn't be built: \(error.localizedDescription)"
                failedCount += batch.count
                failuresInARow += 1
            }
        }
        status = failure.map { .failed($0) } ?? .idle
    }

    /// Progress hops to the main actor in a task of its own, so it can arrive after its batch ended: then it is dropped.
    private func show(_ progress: MapBuildProgress, of batch: MapBuildBatch) {
        guard case .building(let current, _) = status, current == batch else { return }
        status = .building(batch, progress: progress)
    }
}
