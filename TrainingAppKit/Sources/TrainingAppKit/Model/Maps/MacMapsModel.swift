import Foundation
import GeoCore
import Observation
import TrainingCore

/// Keeps the Mac's map blocks up with the athlete's routes (MVP4-106): works out which blocks the routes received
/// from the iPhone need, and builds the ones that are missing, by itself, while the app is open (decided 2026-12-07).
/// The iPhone then fetches them over the direct link.
///
/// It builds a few blocks at a time, those the iPhone asked for first (MVP4-107), then those of the courses (IOS-160):
/// of the planned workouts and races soonest to come first, then of the courses not planned yet; then those of the
/// newest workouts (MVP4-107, part d): each batch's blocks are built as soon as its region files are there, so maps appear while the
/// rest are still to come, instead of all at the end of hours of downloading. The next batch's files download while a
/// batch builds.
@Observable
@MainActor
final class MacMapsModel {
    /// What the model is doing, for the calendar's status bar.
    enum Status: Equatable {
        case idle
        case building(MapBuildBatch, progress: MapBuildProgress)
        /// Blocks are missing, but building waits, for the reason given (MVP4-107).
        case paused(String)
        case failed(String)
    }

    /// The blocks built at once: few enough that the first maps come soon, enough to build side by side. GeoMapKit's
    /// `BlockRequest.recommendedJobs()` builds at most four blocks at once, so a larger batch wouldn't build faster.
    static let batchSize = 4
    /// Failed batches in a row after which the rest is left for later: without a network every batch fails.
    static let failuresBeforeGivingUp = 2
    /// How long a pause lasts before the conditions are looked at again, besides a change of network, which ends it
    /// at once: free disk space has no notice of its own.
    static let pauseRetry = Duration.seconds(15 * 60)

    private(set) var status = Status.idle
    /// The blocks that are built.
    private(set) var builtCount = 0
    private let routes: any RouteStore
    /// The courses whose maps are built before the workouts' (IOS-160); `nil` builds none.
    private let courses: (any CourseStore)?
    /// When each course is first used from the day given on: the date of the soonest planned workout or race that has
    /// it. A course with none is built after the planned ones.
    private let courseUses: (@Sendable (Date) async throws -> [UUID: Date])?
    /// The blocks each course needs, with the change they were worked out for: a course is read once per change.
    private var needsByCourse: [UUID: (tiles: Set<TileID>, modified: Date)] = [:]
    private let builder: any MapBlockBuilding
    /// Why a build waits. The heights wait for the same ones (IOS-165): they are given this, already watching the
    /// network, so that they don't wait for a network report that never comes.
    let conditions: (any MapBuildConditions)?
    /// Looks again after a pause.
    private var retry: Task<Void, Never>?
    /// The blocks each route needs and when it was run, by activity id: a route is read once, not at every update.
    private var needsByActivity: [UUID: (tiles: Set<TileID>, date: Date)] = [:]
    /// The blocks the iPhone asked for. Not kept: the iPhone asks again until it has them.
    private var requested = Set<TileID>()
    private var isUpdating = false
    /// Routes arrived while a build ran: look again before ending, unless the run gives up after failures.
    private var isUpdateRequested = false
    /// Called after each batch that was built, so the map shows the new blocks (MVP4-107, part b).
    var onBuilt: (@MainActor () -> Void)?
    /// Also called after each batch that was built: the heights of the new blocks are made (IOS-163).
    var afterBuilt: (@MainActor () -> Void)?
    /// Called when the network changes, the first report at launch included: the heights, which waited for it, go on.
    var onConditionsChanged: (@MainActor () -> Void)?

    /// The network changed (MVP4-107): a pause ends, and the heights are told (IOS-165).
    func conditionsChanged() async {
        onConditionsChanged?()
        guard case .paused = status else { return }
        await update()
    }

    /// The built blocks, those of the courses first (IOS-163): the order their heights are made in.
    func builtTilesForHeights() async -> [TileID] {
        guard let built = try? await builder.builtTiles() else { return [] }
        let courses = Set(needsByCourse.values.flatMap(\.tiles))
        return built.sorted { a, b in
            let first = courses.contains(a), second = courses.contains(b)
            return first != second ? first : (a.y, a.x) < (b.y, b.x)
        }
    }

    init(
        routes: any RouteStore, builder: any MapBlockBuilding, conditions: (any MapBuildConditions)? = nil,
        courses: (any CourseStore)? = nil, courseUses: (@Sendable (Date) async throws -> [UUID: Date])? = nil
    ) {
        self.routes = routes
        self.courses = courses
        self.courseUses = courseUses
        self.builder = builder
        self.conditions = conditions
    }

    /// Puts blocks the iPhone missed at the front of the line (MVP4-107), whether or not a route here needs them.
    /// A build that runs takes them as its next batch; ``update()`` starts one otherwise.
    func request(_ tiles: Set<TileID>) {
        requested.formUnion(tiles)
    }

    /// Puts the blocks a workout opened on the Mac needs at the front of the line (MVP4-107, part b), and starts a build
    /// for them when none runs. Blocks that are built already are left out by ``missingTiles()``.
    func want(_ route: ActivityRoute) async {
        let tiles = await Task.detached { MapBlockNeeds.tiles(for: [route]) }.value
        await want(tiles: tiles)
    }

    /// Puts `tiles` at the front of the line, and starts a build when none runs: the blocks of a course opened on the
    /// Mac (IOS-160).
    func want(tiles: Set<TileID>) async {
        guard !tiles.isEmpty else { return }
        request(tiles)
        await update()
    }

    /// The blocks the stored routes and courses need, and those asked for, that are neither built nor known to have no
    /// map data: the asked-for ones first; then the courses' (IOS-160), those of the soonest planned workout or race
    /// first, then those of the courses not planned, the last changed first; then those of the newest routes. A hole
    /// between blocks (MVP4-108) goes with the newest of the blocks round it, so a gap in the map of a recent workout is
    /// filled along with it, not after the whole history. Reads only the routes and courses it hasn't read before; a
    /// route or course that was removed stops counting.
    ///
    /// - Parameter today: From when on a planned workout or race counts as to come.
    func missingTiles(asOf today: Date = .now) async throws -> [TileID] {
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
        let (planned, unplanned) = try await courseTiles(asOf: today)
        needed.formUnion(planned.keys)
        needed.formUnion(unplanned.keys)
        let built = try await builder.builtTiles()
        builtCount = built.count
        // The line: asked for, planned courses (soonest first), other courses (last changed first), routes (newest first).
        func place(_ tile: TileID) -> (rank: Int, date: Date) {
            if requested.contains(tile) { return (0, .distantPast) }
            if let use = planned[tile] { return (1, use) }
            if let changed = unplanned[tile] { return (2, changed) }
            return (3, newest[tile] ?? .distantPast)
        }
        return needed.subtracting(built).subtracting(try await builder.emptyTiles()).sorted {
            let first = place($0), second = place($1)
            if first.rank != second.rank { return first.rank < second.rank }
            if first.date != second.date { return first.rank == 1 ? first.date < second.date : first.date > second.date }
            return ($0.y, $0.x) < ($1.y, $1.x)
        }
    }

    /// The blocks of the courses (IOS-160): of the planned ones with the date of their soonest use, of the others with
    /// their last change. A block of both is a planned one.
    private func courseTiles(asOf today: Date) async throws -> (planned: [TileID: Date], unplanned: [TileID: Date]) {
        guard let courses else { return ([:], [:]) }
        let summaries = try await courses.courseSummaries()
        let ids = Set(summaries.map(\.id))
        needsByCourse = needsByCourse.filter { ids.contains($0.key) }
        for summary in summaries where needsByCourse[summary.id]?.modified != summary.modifiedAt {
            guard let course = try await courses.course(id: summary.id) else { continue }
            let tiles = await Task.detached { MapBlockNeeds.tiles(for: course) }.value
            needsByCourse[summary.id] = (tiles, summary.modifiedAt)
        }
        let uses = try await courseUses?(today) ?? [:]
        var planned: [TileID: Date] = [:], unplanned: [TileID: Date] = [:]
        for (id, need) in needsByCourse {
            for tile in need.tiles {
                if let use = uses[id] {
                    planned[tile] = min(planned[tile] ?? .distantFuture, use)
                } else {
                    unplanned[tile] = max(unplanned[tile] ?? .distantPast, need.modified)
                }
            }
        }
        for tile in planned.keys { unplanned[tile] = nil }
        return (planned, unplanned)
    }

    /// Builds the missing blocks, batch by batch. Called when the app opens and when routes came in; the list is made
    /// anew before each batch, so a workout that arrives during a long build is next in line.
    ///
    /// A batch that fails doesn't stop the ones after it, and each block is tried once in a call; the status bar says
    /// how many couldn't be built while the rest goes on. After ``failuresBeforeGivingUp`` failed batches in a row (no
    /// network, say) the run ends, and so does a request for routes that came in meanwhile: their blocks wait for the
    /// next call, at the next routes or the next opening, which also tries the failed ones again.
    ///
    /// While a batch builds, the region files of the batch expected next are downloaded beside it (MVP4-107): the
    /// download is the slow part. That download starts once the batch's own files are there, so that the two never
    /// fetch the same file. The batch that follows is chosen anew all the same; files downloaded for another one are
    /// kept for when its turn comes.
    ///
    /// Before each batch, and before a download ahead, the ``MapBuildConditions`` are asked: on a metered connection
    /// or with little free disk space the run pauses (MVP4-107), and looks again after ``pauseRetry``, or sooner when
    /// called. The pause keeps the count of blocks that couldn't be built.
    ///
    /// Blocks asked for (``request(_:)``, ``want(_:)``) leave the front of the line once they were tried, built or
    /// not: one that keeps failing doesn't hold up the newest workouts. A failed one is still built in its turn, and
    /// the iPhone asks again for what it lacks.
    func update() async {
        guard !isUpdating else {
            isUpdateRequested = true
            return
        }
        retry?.cancel()
        retry = nil
        isUpdating = true
        defer { isUpdating = false }
        var tried = Set<TileID>()
        var failure: String?
        var failedCount = 0
        var failuresInARow = 0
        /// The download ahead of the next batch. Waited for before the next build downloads, so that no two
        /// downloads fetch the same file.
        var ahead: Task<Void, Never>?
        /// The blocks ``ahead`` downloads, for the status bar while it is waited for.
        var aheadPlace: MapBuildBatch?
        defer { ahead?.cancel() }
        while failuresInARow < Self.failuresBeforeGivingUp {
            isUpdateRequested = false
            var batch = Set<TileID>()
            do {
                if let running = ahead, var place = aheadPlace {
                    // The download can take much longer than the build it ran beside: say so meanwhile.
                    place.failed = failedCount
                    status = .building(place, progress: MapBuildProgress(phase: .downloading, fraction: nil))
                    await running.value
                }
                ahead = nil
                aheadPlace = nil
                let missing = try await missingTiles().filter { !tried.contains($0) }
                guard !missing.isEmpty else {
                    if isUpdateRequested { continue }
                    break
                }
                if let reason = await conditions?.pauseReason() {
                    status = .paused(reason + MapBuildBatch.failedText(failedCount))
                    retry = Task { [weak self] in
                        try? await Task.sleep(for: Self.pauseRetry)
                        if !Task.isCancelled { await self?.update() }
                    }
                    return
                }
                batch = Set(missing.prefix(Self.batchSize))
                let place = MapBuildBatch(
                    first: tried.count + 1, count: batch.count, total: tried.count + missing.count, failed: failedCount)
                tried.formUnion(batch)
                status = .building(place, progress: MapBuildProgress(phase: .downloading, fraction: nil))
                try await builder.download(batch) { [weak self] progress in
                    Task { @MainActor in self?.show(progress, of: place) }
                }
                let next = Set(missing.dropFirst(batch.count).prefix(Self.batchSize))
                if !next.isEmpty, await conditions?.pauseReason() == nil {
                    let nextPlace = MapBuildBatch(
                        first: tried.count + 1, count: next.count, total: place.total, failed: failedCount)
                    aheadPlace = nextPlace
                    // A failure here shows when the next batch builds. Its progress shows once this batch is built.
                    ahead = Task { [builder] in
                        try? await builder.download(next) { [weak self] progress in
                            Task { @MainActor in self?.show(progress, of: nextPlace) }
                        }
                    }
                }
                try await builder.build(batch) { [weak self] progress in
                    Task { @MainActor in self?.show(progress, of: place) }
                }
                builtCount = try await builder.builtTiles().count
                failuresInARow = 0
                onBuilt?()
                afterBuilt?()
            } catch is CancellationError {
                status = .idle
                return
            } catch {
                failure = "The maps couldn't be built: \(error.localizedDescription)"
                failedCount += batch.count
                failuresInARow += 1
            }
            requested.subtract(batch)
        }
        status = failure.map { .failed($0) } ?? .idle
    }

    /// Progress hops to the main actor in a task of its own, so it can arrive after its batch ended: then it is dropped.
    private func show(_ progress: MapBuildProgress, of batch: MapBuildBatch) {
        // The failed count may have grown since the progress was sent; the blocks are what tell batches apart.
        guard case .building(let current, _) = status, current.first == batch.first, current.count == batch.count
        else { return }
        status = .building(current, progress: progress)
    }
}
