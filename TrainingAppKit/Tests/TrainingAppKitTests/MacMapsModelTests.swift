import FeatureStore
import Foundation
import GeoCore
import Synchronization
import Testing
import TrainingCore

@testable import TrainingAppKit

/// Builds nothing: records what it was asked and remembers it as built, or as empty when it is in `sea`.
final class FakeBlockBuilder: MapBlockBuilding {
    private struct State {
        var built = Set<TileID>()
        var empty = Set<TileID>()
        var requests: [Set<TileID>] = []
        var downloads: [Set<TileID>] = []
        var failure = false
        var failing = Set<TileID>()
    }

    private let state = Mutex(State())
    private let sea: Set<TileID>

    init(sea: Set<TileID> = []) { self.sea = sea }

    var requests: [Set<TileID>] { state.withLock { $0.requests } }
    var downloads: [Set<TileID>] { state.withLock { $0.downloads } }
    func fail() { state.withLock { $0.failure = true } }
    /// Every batch with one of these blocks fails.
    func fail(_ tiles: Set<TileID>) { state.withLock { $0.failing = tiles } }
    /// Run during each build, as something happening while it takes its time.
    let during = Mutex<(@Sendable () async -> Void)?>(nil)

    func builtTiles() async throws -> Set<TileID> { state.withLock { $0.built } }
    func emptyTiles() async throws -> Set<TileID> { state.withLock { $0.empty } }

    /// Run during each download, after it is recorded.
    let duringDownload = Mutex<(@Sendable (Set<TileID>) async -> Void)?>(nil)

    func download(_ tiles: Set<TileID>, progress: @escaping @Sendable (MapBuildProgress) -> Void) async throws {
        state.withLock { $0.downloads.append(tiles) }
        await duringDownload.withLock { $0 }?(tiles)
    }

    func build(_ tiles: Set<TileID>, progress: @escaping @Sendable (MapBuildProgress) -> Void) async throws {
        progress(MapBuildProgress(phase: .building, fraction: 0.5))
        struct Failed: Error {}
        await during.withLock { $0 }?()
        try state.withLock {
            $0.requests.append(tiles)
            if $0.failure || !$0.failing.isDisjoint(with: tiles) { throw Failed() }
            $0.built.formUnion(tiles.subtracting(sea))
            $0.empty.formUnion(tiles.intersection(sea))
        }
    }
}

/// Holds the build back while `reason` is set.
private final class FakeConditions: MapBuildConditions {
    let reason = Mutex<String?>(nil)
    func pauseReason() async -> String? { reason.withLock { $0 } }
}

/// Counts how often routes are read.
private final class CountingRoutes: RouteStore {
    let store = InMemoryStore()
    private let reads = Mutex(0)
    var readCount: Int { reads.withLock { $0 } }

    func saveRoute(_ route: ActivityRoute) async throws { try await store.saveRoute(route) }
    func route(activityID: UUID) async throws -> ActivityRoute? {
        reads.withLock { $0 += 1 }
        return try await store.route(activityID: activityID)
    }
    func activityIDsWithRoute() async throws -> Set<UUID> { try await store.activityIDsWithRoute() }
    func deleteRoute(activityID: UUID) async throws { try await store.deleteRoute(activityID: activityID) }
    func activityIDsCheckedWithoutRoute() async throws -> Set<UUID> { try await store.activityIDsCheckedWithoutRoute() }
    func markCheckedWithoutRoute(_ activityIDs: Set<UUID>) async throws { try await store.markCheckedWithoutRoute(activityIDs) }
    func unmarkCheckedWithoutRoute(_ activityIDs: Set<UUID>) async throws { try await store.unmarkCheckedWithoutRoute(activityIDs) }
}

@MainActor
@Suite("The Mac's map blocks (MVP4-106)")
struct MacMapsModelTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func route(_ coordinates: [(Double, Double)]) -> ActivityRoute {
        ActivityRoute(activityID: UUID(), points: coordinates.enumerated().map {
            RoutePoint(latitude: $0.element.0, longitude: $0.element.1, altitude: nil, timestamp: start.addingTimeInterval(Double($0.offset)))
        })
    }

    @Test("A route in the middle of its zoom-9 blocks needs those, and invalid points none")
    func tiles() throws {
        let utrecht = route([(52.27, 5.27), (52.28, 5.28)])
        let across = route([(52.27, 5.27), (52.27, 5.27 + 360.0 / 512)])  // one block width east
        let invalid = route([(.nan, 5), (91, 5)])

        #expect(MapBlockNeeds.tiles(for: [utrecht]).count == 1)
        #expect(MapBlockNeeds.tiles(for: [across]).count == 2)
        #expect(MapBlockNeeds.tiles(for: [invalid]).isEmpty)
        let tile = try #require(MapBlockNeeds.tiles(for: [utrecht]).first)
        #expect(tile.zoom == 9)
        #expect(tile == TileID.containing(Coordinate(latitude: 52.27, longitude: 5.27), zoom: 9))
    }

    private func tile(_ x: Int, _ y: Int) -> TileID { TileID(zoom: 9, x: x, y: y)! }

    @Test("A route within 10 km of a block's edge needs the block beyond it too")
    func margin() {
        let block = tile(263, 168)
        let latitude = (block.northWest.latitude + block.southEast.latitude) / 2
        // About 7 km and 14 km in from the west edge: a block is about 48 km wide here.
        let near = route([(latitude, block.northWest.longitude + 0.10)])
        let clear = route([(latitude, block.northWest.longitude + 0.20)])
        let corner = route([(block.southEast.latitude + 0.05, block.southEast.longitude - 0.10)])

        #expect(MapBlockNeeds.tiles(for: [near]) == [block, tile(262, 168)])
        #expect(MapBlockNeeds.tiles(for: [clear]) == [block])
        #expect(MapBlockNeeds.tiles(for: [corner]) == [block, tile(264, 168), tile(263, 169), tile(264, 169)])
    }

    @Test("A point at the edge of the tile grid needs the top row; one beyond it, none")
    func edgeOfTheGrid() {
        let top = MapBlockNeeds.tiles(for: [route([(85.0, 5)])])

        // The rows are less than 0.1° high up here, so the margin reaches a few of them.
        #expect(top.contains { $0.y == 0 })
        #expect(top.contains(TileID.containing(Coordinate(latitude: 85.0, longitude: 5), zoom: 9)!))
        #expect(MapBlockNeeds.tiles(for: [route([(85.1, 5)])]).isEmpty)
    }

    @Test("The margin reaches across the antimeridian")
    func antimeridian() {
        let tiles = MapBlockNeeds.tiles(for: [route([(0.35, 179.99)])])

        #expect(Set(tiles.map(\.x)) == [511, 0])
    }

    @Test("An enclosed hole is filled; an open bay and a very large enclosed area are not")
    func holes() {
        /// The blocks round a rectangle of `width` by `height` blocks with its north-west corner at 101, 101.
        func ring(width: Int, height: Int) -> Set<TileID> {
            var tiles = Set<TileID>()
            for x in 100...(101 + width) { tiles.formUnion([tile(x, 100), tile(x, 101 + height)]) }
            for y in 100...(101 + height) { tiles.formUnion([tile(100, y), tile(101 + width, y)]) }
            return tiles
        }

        let small = ring(width: 2, height: 1)
        #expect(MapBlockNeeds.fillingHoles(in: small) == small.union([tile(101, 101), tile(102, 101)]))
        #expect(MapBlockNeeds.holes(in: small) == [[tile(101, 101), tile(102, 101)]])

        let largest = ring(width: 3, height: 3)
        #expect(MapBlockNeeds.fillingHoles(in: largest).count == largest.count + 9)

        let large = ring(width: 5, height: 2)
        #expect(MapBlockNeeds.fillingHoles(in: large) == large)

        let bay = small.subtracting([tile(101, 100)])
        #expect(MapBlockNeeds.fillingHoles(in: bay) == bay)
    }

    @Test("Routes that enclose a block together get it built")
    func holeBetweenRoutes() async throws {
        let store = InMemoryStore()
        // One route for each of the eight blocks round 263, 168.
        for dx in -1...1 {
            for dy in -1...1 where dx != 0 || dy != 0 {
                let block = tile(263 + dx, 168 + dy)
                try await store.saveRoute(route([(
                    (block.northWest.latitude + block.southEast.latitude) / 2,
                    (block.northWest.longitude + block.southEast.longitude) / 2
                )]))
            }
        }
        let model = MacMapsModel(routes: store, builder: FakeBlockBuilder())

        let missing = try await model.missingTiles()

        #expect(missing.count == 9)
        #expect(missing.contains(tile(263, 168)))
    }

    /// A route in the middle of the block `column` to the east of 200, 168, run `day` days after ``start``.
    private func route(column: Int, day: Int) -> ActivityRoute { route(in: block(column: column), day: day) }

    /// A route in the middle of `block`, run `day` days after ``start``.
    private func route(in block: TileID, day: Int) -> ActivityRoute {
        let point = RoutePoint(
            latitude: (block.northWest.latitude + block.southEast.latitude) / 2,
            longitude: (block.northWest.longitude + block.southEast.longitude) / 2,
            altitude: nil, timestamp: start.addingTimeInterval(Double(day) * 86_400))
        return ActivityRoute(activityID: UUID(), points: [point])
    }

    private func block(column: Int) -> TileID { tile(200 + column * 2, 168) }

    @Test("Blocks are built a few at a time, those of the newest workouts first")
    func batches() async throws {
        let store = InMemoryStore()
        for column in 0..<6 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        let model = MacMapsModel(routes: store, builder: builder)

        await model.update()

        #expect(builder.requests == [Set((2..<6).map(block)), Set((0..<2).map(block))])
        #expect(model.builtCount == 6)
        #expect(model.status == .idle)
    }

    @Test("Blocks the iPhone asked for are built first, also one no route here needs (MVP4-107)")
    func requested() async throws {
        let store = InMemoryStore()
        for column in 0..<6 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        let model = MacMapsModel(routes: store, builder: builder)
        model.request([block(column: 0), block(column: 20)])

        await model.update()

        #expect(builder.requests.first == Set([0, 20, 5, 4].map(block)))
        #expect(builder.requests.last == Set([3, 2, 1].map(block)))
        #expect(try await model.missingTiles().isEmpty)
    }

    @Test("A request from the iPhone starts a build and leaves the calendar alone (MVP4-107)")
    func receivedRequest() async throws {
        let builder = FakeBlockBuilder()
        let maps = MacMapsModel(routes: InMemoryStore(), builder: builder)
        let session = PlanningSession(
            makeModel: {
                let store = InMemoryStore()
                return TrainingModel(
                    stores: StoreSet(
                        activityStore: store, planStore: store, workoutStore: store,
                        cycleStore: store, raceStore: store, athleteStore: store, trainingPlanStore: store
                    ),
                    athlete: .fixture()
                )
            }, makeLink: nil, makeMaps: { maps })
        await session.open(asOf: start)

        await session.received(LinkReceiver.Summary(wantedBlocks: [MapBlockPlace(x: 200, y: 168)]), asOf: start)
        for _ in 0..<1_000 where builder.requests.isEmpty { try await Task.sleep(for: .milliseconds(2)) }

        #expect(builder.requests == [[block(column: 0)]])
    }

    @Test("An old workout opened on the Mac has its blocks built first, and the map is told (MVP4-107, part b)")
    func openedOnTheMac() async throws {
        let store = InMemoryStore()
        let routes = (0..<6).map { route(column: $0, day: $0) }
        for route in routes { try await store.saveRoute(route) }
        let builder = FakeBlockBuilder()
        let model = MacMapsModel(routes: store, builder: builder)
        var builtBatches = 0
        model.onBuilt = { builtBatches += 1 }

        await model.want(routes[0])

        #expect(builder.requests.first == Set([0, 5, 4, 3].map(block)))
        #expect(builder.requests.count == 2)
        #expect(builtBatches == 2)
    }

    @Test("Opening a workout on the Mac reads its route from the model and builds its map first (MVP4-107, part b)")
    func sessionRouteSource() async throws {
        let store = InMemoryStore()
        let opened = route(column: 0, day: 0)
        try await store.saveRoute(opened)
        try await store.saveRoute(route(column: 1, day: 5))
        let builder = FakeBlockBuilder()
        let maps = MacMapsModel(routes: store, builder: builder)
        let (library, _) = try MapTestSupport.library()
        let session = PlanningSession(
            makeModel: {
                TrainingModel(
                    stores: StoreSet(
                        activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store,
                        athleteStore: store, trainingPlanStore: store, routeStore: store
                    ),
                    athlete: .fixture()
                )
            },
            makeLink: nil, makeMaps: { maps },
            makeRouteSource: { maps, route in
                ActivityRouteSource(
                    library: library, supply: { .builtHere }, route: route, note: { await maps.want($0) })
            })
        await session.open(asOf: start)
        let source = try #require(session.routeSource)
        #expect(source.supply() == .builtHere)

        #expect(try await source.route(activityID: opened.activityID) == opened)
        await source.noting?.value
        // The opening's own build may still be running: the wanted blocks then join it.
        for _ in 0..<1_000 where !(try await maps.missingTiles().isEmpty) { try await Task.sleep(for: .milliseconds(2)) }

        #expect(builder.requests.flatMap { $0 }.contains(block(column: 0)))
        #expect(try await maps.missingTiles().isEmpty)
    }

    @Test("The next batch's files download while a batch builds, after the batch's own (MVP4-107)")
    func downloadsAhead() async throws {
        let store = InMemoryStore()
        for column in 0..<10 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        // Each build waits for the download ahead of it, which then has to run beside it.
        builder.during.withLock {
            $0 = { [builder] in
                let count = builder.requests.count
                for _ in 0..<1_000 where builder.downloads.count < 2 * count + 2 && count < 2 {
                    try? await Task.sleep(for: .milliseconds(2))
                }
            }
        }
        let model = MacMapsModel(routes: store, builder: builder)

        await model.update()

        let first = Set((6..<10).map(block)), second = Set((2..<6).map(block)), third = Set((0..<2).map(block))
        #expect(builder.requests == [first, second, third])
        #expect(builder.downloads == [first, second, second, third, third])
    }

    @Test("A build pauses when the conditions say so, and goes on when they no longer do (MVP4-107)")
    func pauses() async throws {
        let store = InMemoryStore()
        for column in 0..<6 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        let conditions = FakeConditions()
        conditions.reason.withLock { $0 = "metered" }
        let model = MacMapsModel(routes: store, builder: builder, conditions: conditions)

        await model.update()

        #expect(model.status == .paused("metered"))
        #expect(builder.requests.isEmpty)
        #expect(builder.downloads.isEmpty)

        conditions.reason.withLock { $0 = nil }
        await model.update()

        #expect(model.status == .idle)
        #expect(builder.requests.count == 2)
    }

    @Test("A change of network ends a pause and tells the heights, which share the maps' conditions")
    func networkChangeResumesAndTellsHeights() async throws {
        let store = InMemoryStore()
        for column in 0..<2 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        let conditions = FakeConditions()
        conditions.reason.withLock { $0 = "metered" }
        let model = MacMapsModel(routes: store, builder: builder, conditions: conditions)
        var told = 0
        model.onConditionsChanged = { told += 1 }
        await model.update()
        #expect(model.status == .paused("metered"))
        // The heights are given these same conditions (IOS-165).
        #expect(model.conditions as? FakeConditions === conditions)

        conditions.reason.withLock { $0 = nil }
        await model.conditionsChanged()

        #expect(told == 1)
        #expect(model.status == .idle)
        #expect(builder.requests.count == 1)

        await model.conditionsChanged()
        #expect(told == 2)
        #expect(builder.requests.count == 1)
    }

    @Test("Nothing to build is no pause, whatever the conditions")
    func nothingToPause() async throws {
        let conditions = FakeConditions()
        conditions.reason.withLock { $0 = "metered" }
        let model = MacMapsModel(routes: InMemoryStore(), builder: FakeBlockBuilder(), conditions: conditions)

        await model.update()

        #expect(model.status == .idle)
    }

    #if os(macOS)
    @Test("The Mac waits until the network is known, on a metered connection, in Low Data Mode and below 5 GB free")
    func systemConditions() {
        typealias Conditions = SystemMapBuildConditions
        let plenty: Int64 = 50_000_000_000
        let fine = Conditions.Connection()
        #expect(Conditions.reason(connection: fine, freeBytes: plenty) == nil)
        #expect(Conditions.reason(connection: fine, freeBytes: nil) == nil)
        #expect(Conditions.reason(connection: nil, freeBytes: plenty)?.contains("network") == true)
        #expect(Conditions.reason(connection: .init(isExpensive: true), freeBytes: plenty)?.contains("metered") == true)
        #expect(Conditions.reason(connection: .init(isConstrained: true), freeBytes: plenty)?.contains("Low Data Mode") == true)
        #expect(Conditions.reason(connection: fine, freeBytes: 1_000_000_000)?.contains("disk space") == true)
    }
    #endif

    @Test("While the download ahead is waited for, the status bar shows it as the next batch's download")
    func aheadStatus() async throws {
        let store = InMemoryStore()
        for column in 0..<8 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        let model = MacMapsModel(routes: store, builder: builder)
        let second = Set((0..<4).map(block))
        let seen = Mutex<MacMapsModel.Status?>(nil)
        builder.duringDownload.withLock {
            $0 = { [builder] tiles in
                // Only the download ahead: it outlasts the first batch's build.
                guard tiles == second, builder.downloads.count == 2 else { return }
                for _ in 0..<1_000 {
                    let status = await MainActor.run { model.status }
                    if case .building(let batch, let progress) = status, batch.first == 5,
                       progress.phase == .downloading {
                        seen.withLock { $0 = status }
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(2))
                }
            }
        }

        await model.update()

        guard case .building(let batch, _) = seen.withLock({ $0 }) else {
            Issue.record("the next batch's download was not shown")
            return
        }
        #expect(batch.count == 4 && batch.total == 8)
        #expect(builder.requests.count == 1 || builder.requests.count == 2)
    }

    @Test("A block asked for leaves the front of the line once it was tried (MVP4-107)")
    func requestedTried() async throws {
        let store = InMemoryStore()
        for column in 0..<6 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        builder.fail([block(column: 0)])
        let model = MacMapsModel(routes: store, builder: builder)
        model.request([block(column: 0)])

        await model.update()

        #expect(builder.requests.first == Set([0, 5, 4, 3].map(block)))
        // The failed batch waits in the order of its workouts, the oldest last, no longer at the front.
        #expect(try await model.missingTiles() == [5, 4, 3, 0].map(block))
    }

    @Test("A pause keeps the count of blocks that couldn't be built")
    func pauseKeepsFailures() async throws {
        let store = InMemoryStore()
        for column in 0..<8 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        builder.fail([block(column: 7)])
        let conditions = FakeConditions()
        builder.during.withLock { $0 = { conditions.reason.withLock { $0 = "metered" } } }
        let model = MacMapsModel(routes: store, builder: builder, conditions: conditions)

        await model.update()

        #expect(model.status == .paused("metered (4 couldn't be built)"))
    }

    @Test("No download ahead starts during a pause")
    func noAheadWhenPaused() async throws {
        let store = InMemoryStore()
        for column in 0..<8 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        let conditions = FakeConditions()
        builder.duringDownload.withLock { $0 = { _ in conditions.reason.withLock { $0 = "metered" } } }
        let model = MacMapsModel(routes: store, builder: builder, conditions: conditions)

        await model.update()

        #expect(builder.downloads == [Set((4..<8).map(block))])
        #expect(builder.requests.count == 1)
        #expect(model.status == .paused("metered"))
    }

    @Test("A hole is built along with the newest of the blocks round it, not last")
    func holeGoesWithItsSurroundings() async throws {
        let store = InMemoryStore()
        // Eight old routes round 263, 168, one of them (to its west) recent, and a route elsewhere in between.
        for dx in -1...1 {
            for dy in -1...1 where dx != 0 || dy != 0 {
                try await store.saveRoute(route(in: tile(263 + dx, 168 + dy), day: dx == -1 && dy == 0 ? 10 : 0))
            }
        }
        try await store.saveRoute(route(column: 0, day: 5))
        let model = MacMapsModel(routes: store, builder: FakeBlockBuilder())

        let missing = try await model.missingTiles()

        #expect(Array(missing.prefix(3)) == [tile(262, 168), tile(263, 168), block(column: 0)])
    }

    @Test("A workout that arrives during a build is in the next batch")
    func arrivesDuringBuild() async throws {
        let store = InMemoryStore()
        for column in 0..<6 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        let new = route(column: 9, day: 100)
        builder.during.withLock { $0 = { try? await store.saveRoute(new) } }
        let model = MacMapsModel(routes: store, builder: builder)

        await model.update()

        #expect(builder.requests.count == 2)
        #expect(builder.requests.last == Set([block(column: 9), block(column: 0), block(column: 1)]))
    }

    @Test("A failed batch doesn't stop the next; two in a row do")
    func failedBatches() async throws {
        let store = InMemoryStore()
        for column in 0..<12 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        builder.fail([block(column: 11)])  // in the first batch
        let model = MacMapsModel(routes: store, builder: builder)

        await model.update()

        #expect(builder.requests.count == 3)
        #expect(model.builtCount == 8)
        guard case .failed = model.status else {
            Issue.record("expected a failure, got \(model.status)")
            return
        }

        let offline = FakeBlockBuilder()
        offline.fail()
        await MacMapsModel(routes: store, builder: offline).update()
        #expect(offline.requests.count == 2)
    }

    @Test("A batch that builds after a failed one starts the count of failures in a row again")
    func failuresInARowStartAgain() async throws {
        let store = InMemoryStore()
        for column in 0..<16 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        builder.fail([block(column: 15), block(column: 7)])  // in the first and the third batch
        let model = MacMapsModel(routes: store, builder: builder)
        let failedShown = Mutex<[Int]>([])
        builder.during.withLock {
            $0 = { @MainActor in
                if case .building(let batch, _) = model.status { failedShown.withLock { $0.append(batch.failed) } }
            }
        }

        await model.update()

        #expect(builder.requests.count == 4)
        #expect(model.builtCount == 8)
        #expect(failedShown.withLock { $0 } == [0, 4, 4, 8])
        guard case .failed = model.status else {
            Issue.record("expected a failure, got \(model.status)")
            return
        }
    }

    @Test("An update asked for during a build doesn't start a second build beside it")
    func updateDuringBuild() async throws {
        let store = InMemoryStore()
        for column in 0..<6 { try await store.saveRoute(route(column: column, day: column)) }
        let builder = FakeBlockBuilder()
        let model = MacMapsModel(routes: store, builder: builder)
        builder.during.withLock { $0 = { @MainActor in await model.update() } }

        await model.update()

        #expect(builder.requests == [Set((2..<6).map(block)), Set((0..<2).map(block))])
        #expect(model.status == .idle)
    }

    @Test("The status says which of the blocks are being built")
    func batchText() {
        #expect(MapBuildBatch(first: 1, count: 1, total: 1).text == "1 map block")
        #expect(MapBuildBatch(first: 1, count: 3, total: 3).text == "3 map blocks")
        #expect(MapBuildBatch(first: 5, count: 4, total: 30).text == "map blocks 5–8 of 30")
        #expect(MapBuildBatch(first: 9, count: 1, total: 9).text == "map block 9 of 9")
        #expect(MapBuildBatch(first: 9, count: 4, total: 30).failedText == "")
        #expect(MapBuildBatch(first: 9, count: 4, total: 30, failed: 4).failedText == " (4 couldn't be built)")
    }

    @Test("Only the missing blocks are built, once")
    func buildsMissing() async throws {
        let store = InMemoryStore()
        try await store.saveRoute(route([(52.27, 5.27)]))
        let builder = FakeBlockBuilder()
        let model = MacMapsModel(routes: store, builder: builder)

        await model.update()
        #expect(builder.requests.count == 1)
        #expect(model.builtCount == 1)
        #expect(model.status == .idle)

        try await store.saveRoute(route([(52.27, 5.27), (48.70, 2.60)]))  // Utrecht again, and Paris
        await model.update()
        #expect(builder.requests.count == 2)
        #expect(builder.requests.last?.count == 1)
        #expect(model.builtCount == 2)

        await model.update()
        #expect(builder.requests.count == 2)
    }

    @Test("A failed build says so, and the next update tries again")
    func failure() async throws {
        let store = InMemoryStore()
        try await store.saveRoute(route([(52.27, 5.27)]))
        let builder = FakeBlockBuilder()
        builder.fail()
        let model = MacMapsModel(routes: store, builder: builder)

        await model.update()

        guard case .failed = model.status else {
            Issue.record("expected a failure, got \(model.status)")
            return
        }
        await model.update()
        #expect(builder.requests.count == 2)
    }

    @Test("A block without map data is tried once, not at every update")
    func emptyBlocks() async throws {
        let store = InMemoryStore()
        let ferry = route([(52.27, 5.27), (54.0, 3.0)])  // Utrecht, and the North Sea
        try await store.saveRoute(ferry)
        let sea = try #require(TileID.containing(Coordinate(latitude: 54.0, longitude: 3.0), zoom: 9))
        let builder = FakeBlockBuilder(sea: [sea])
        let model = MacMapsModel(routes: store, builder: builder)

        await model.update()
        await model.update()

        #expect(builder.requests.count == 1)
        #expect(model.builtCount == 1)
        #expect(try await model.missingTiles().isEmpty)
    }

    @Test("Each route is read once; a removed route stops counting")
    func readsRoutesOnce() async throws {
        let routes = CountingRoutes()
        let utrecht = route([(52.27, 5.27)])
        try await routes.saveRoute(utrecht)
        let builder = FakeBlockBuilder()
        let model = MacMapsModel(routes: routes, builder: builder)

        await model.update()
        await model.update()
        #expect(routes.readCount == 1)

        try await routes.saveRoute(route([(48.70, 2.60)]))
        try await routes.deleteRoute(activityID: utrecht.activityID)
        #expect(try await model.missingTiles().count == 1)  // Paris; Utrecht's block is built
        #expect(routes.readCount == 2)
    }

    #if os(macOS)
    @Test("The Mac reads the blocks of a manifest as GeoMapKit writes it, and its empty blocks")
    func manifest() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "blocks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let manifest = StoreManifest(
            formatVersion: 1, classifierVersion: 18, storageZoom: 13, blockZoom: 9, bands: [.overview], profile: "full",
            attribution: "OSM", blocks: [StoreManifest.Block(x: 262, y: 168, file: "9-262-168.gmk", bytes: 100, builtAt: Date())]
        )
        try manifest.jsonData().write(to: folder.appending(path: "manifest.json"))
        let builder = GeofabrikMacBuilder(blocksFolder: folder, sourcesFolder: folder.appending(path: "Sources"))

        #expect(try await builder.builtTiles() == [TileID(zoom: 9, x: 262, y: 168)!])
        #expect(try await builder.emptyTiles().isEmpty)
    }
    #endif
}
