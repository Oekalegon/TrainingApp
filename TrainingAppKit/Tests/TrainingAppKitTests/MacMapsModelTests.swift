import Foundation
import GeoCore
import Synchronization
import Testing
import TrainingCore

@testable import TrainingAppKit

/// Builds nothing: records what it was asked and remembers it as built.
private final class FakeBlockBuilder: MapBlockBuilding {
    private let state = Mutex<(built: Set<TileID>, requests: [Set<TileID>], failure: Bool)>(([], [], false))

    var requests: [Set<TileID>] { state.withLock { $0.requests } }
    func fail() { state.withLock { $0.failure = true } }

    func builtTiles() async throws -> Set<TileID> { state.withLock { $0.built } }

    func build(_ tiles: Set<TileID>, progress: @escaping @Sendable (MapBuildProgress) -> Void) async throws {
        progress(MapBuildProgress(phase: .building, fraction: 0.5))
        struct Failed: Error {}
        try state.withLock {
            $0.requests.append(tiles)
            if $0.failure { throw Failed() }
            $0.built.formUnion(tiles)
        }
    }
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
}
