import FeatureStore
import Foundation
import GeoCore
import Synchronization
import Testing
import TrainingCore

@testable import TrainingAppKit

@Suite("Map blocks the iPhone asks for (MVP4-107)")
struct WantedMapBlocksTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "wanted-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The middle of a block, so that the route needs that one only.
    private let route = ActivityRoute(activityID: UUID(), points: [
        RoutePoint(latitude: 52.27, longitude: 5.27, altitude: nil, timestamp: Date(timeIntervalSince1970: 1_800_000_000))
    ])

    private var block: MapBlockPlace {
        let tile = TileID.containing(Coordinate(latitude: 52.27, longitude: 5.27), zoom: MapBlockNeeds.blockZoom)!
        return MapBlockPlace(x: tile.x, y: tile.y)
    }

    private func set(_ places: [MapBlockPlace]) -> StoreManifest {
        StoreManifest(
            formatVersion: 1, classifierVersion: 1, storageZoom: 13, blockZoom: 9, bands: ZoomBand.allCases,
            profile: "full", attribution: "© OpenStreetMap contributors",
            blocks: places.map {
                StoreManifest.Block(x: $0.x, y: $0.y, file: "9-\($0.x)-\($0.y).gmk", bytes: 3, builtAt: .distantPast)
            }
        )
    }

    @Test("A missed block is kept across launches until it has been fetched")
    func kept() async throws {
        let folder = try folder()
        let maps = MacMapBlocks(folder: folder.appending(path: "blocks"))
        let file = folder.appending(path: "wanted.json")
        await WantedMapBlocks(file: file, maps: maps).note(route)

        let later = WantedMapBlocks(file: file, maps: maps)
        #expect(await later.blocks() == [block])

        let incoming = try maps.incomingFile()
        try Data([1, 2, 3]).write(to: incoming)
        let set = set([block])
        try maps.add(set.blocks[0], from: incoming, of: set)

        #expect(await later.blocks().isEmpty)
        await later.note(route)
        #expect(await later.blocks().isEmpty)
    }

    @Test("A check tells the Mac which blocks were missed")
    func asked() async throws {
        let folder = try folder()
        let wanted = WantedMapBlocks(file: folder.appending(path: "wanted.json"), maps: MacMapBlocks(folder: folder))
        await wanted.note(route)
        let receiver = LinkReceiver(inbox: LinkInbox(directory: folder.appending(path: "inbox")), store: InMemoryStore())
        var sender = LinkSender(store: InMemoryStore(), profile: { nil })
        sender.wanted = wanted
        let (phone, mac) = MemoryLinkChannel.pair()
        let summary = Mutex(LinkReceiver.Summary())
        let served = Task { try await receiver.serve(mac) { new in summary.withLock { $0 = new } } }

        _ = try await sender.check(phone)
        try await served.value

        #expect(summary.withLock { $0.wantedBlocks } == [block])
        // Asking changes no data on the Mac.
        #expect(!summary.withLock { $0.changedSomething })
    }

    @Test("The missed blocks are fetched first")
    func fetchedFirst() async throws {
        let folder = try folder()
        let maps = MacMapBlocks(folder: folder.appending(path: "phone"))
        let wanted = WantedMapBlocks(file: folder.appending(path: "wanted.json"), maps: maps)
        await wanted.note(route)
        let set = set([MapBlockPlace(x: 1, y: 1), block])
        for block in set.blocks { try Data([1, 2, 3]).write(to: folder.appending(path: block.file)) }
        try set.jsonData().write(to: folder.appending(path: "manifest.json"))
        let receiver = LinkReceiver(
            inbox: LinkInbox(directory: folder.appending(path: "inbox")), store: InMemoryStore(), mapBlocksFolder: folder)
        var sender = LinkSender(store: InMemoryStore(), profile: { nil })
        sender.wanted = wanted
        let (phone, mac) = MemoryLinkChannel.pair()
        let served = Task { try await receiver.serve(mac) }
        let order = Mutex<[Int]>([])

        try await sender.fetch(set.blocks, of: set, into: maps, on: phone, added: { _ in
            let count = maps.manifest()?.blocks.last?.x ?? -1
            order.withLock { $0.append(count) }
        })
        try await served.value

        #expect(order.withLock { $0 } == [block.x, 1])
    }
}
