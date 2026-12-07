import FeatureStore
import Foundation
import GeoCore
import Synchronization
import Testing
import TrainingCore

@testable import TrainingAppKit

/// Builds nothing: records what it was asked and remembers it as built, or as empty when it is in `sea`.
private final class FakeBlockBuilder: MapBlockBuilding {
    private struct State {
        var built = Set<TileID>()
        var empty = Set<TileID>()
        var requests: [Set<TileID>] = []
        var failure = false
    }

    private let state = Mutex(State())
    private let sea: Set<TileID>

    init(sea: Set<TileID> = []) { self.sea = sea }

    var requests: [Set<TileID>] { state.withLock { $0.requests } }
    func fail() { state.withLock { $0.failure = true } }

    func builtTiles() async throws -> Set<TileID> { state.withLock { $0.built } }
    func emptyTiles() async throws -> Set<TileID> { state.withLock { $0.empty } }

    func build(_ tiles: Set<TileID>, progress: @escaping @Sendable (MapBuildProgress) -> Void) async throws {
        progress(MapBuildProgress(phase: .building, fraction: 0.5))
        struct Failed: Error {}
        try state.withLock {
            $0.requests.append(tiles)
            if $0.failure { throw Failed() }
            $0.built.formUnion(tiles.subtracting(sea))
            $0.empty.formUnion(tiles.intersection(sea))
        }
    }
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

    @Test("A route needs every zoom-9 block it passes through, and invalid points none")
    func tiles() throws {
        let utrecht = route([(52.09, 5.12), (52.10, 5.13)])
        let across = route([(52.09, 5.12), (52.09, 5.12 + 360.0 / 512)])  // one block width east
        let invalid = route([(.nan, 5), (91, 5)])

        #expect(MapBlockNeeds.tiles(for: [utrecht]).count == 1)
        #expect(MapBlockNeeds.tiles(for: [across]).count == 2)
        #expect(MapBlockNeeds.tiles(for: [invalid]).isEmpty)
        let tile = try #require(MapBlockNeeds.tiles(for: [utrecht]).first)
        #expect(tile.zoom == 9)
        #expect(tile == TileID.containing(Coordinate(latitude: 52.09, longitude: 5.12), zoom: 9))
    }

    @Test("Only the missing blocks are built, once")
    func buildsMissing() async throws {
        let store = InMemoryStore()
        try await store.saveRoute(route([(52.09, 5.12)]))
        let builder = FakeBlockBuilder()
        let model = MacMapsModel(routes: store, builder: builder)

        await model.update()
        #expect(builder.requests.count == 1)
        #expect(model.builtCount == 1)
        #expect(model.status == .idle)

        try await store.saveRoute(route([(52.09, 5.12), (48.85, 2.35)]))  // Utrecht again, and Paris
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
        try await store.saveRoute(route([(52.09, 5.12)]))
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
        let ferry = route([(52.09, 5.12), (54.0, 3.0)])  // Utrecht, and the North Sea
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
        let utrecht = route([(52.09, 5.12)])
        try await routes.saveRoute(utrecht)
        let builder = FakeBlockBuilder()
        let model = MacMapsModel(routes: routes, builder: builder)

        await model.update()
        await model.update()
        #expect(routes.readCount == 1)

        try await routes.saveRoute(route([(48.85, 2.35)]))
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
