import FeatureStore
import Foundation
import MapLibrary
import Synchronization
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Map blocks from the Mac on the iPhone (MVP4-106)")
struct MacMapBlocksTests {
    private let today = Date(timeIntervalSince1970: 1_700_000_000)
    private let built = Date(timeIntervalSince1970: 1_690_000_000)

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "maps-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A Mac's block folder with blocks of these sizes, filled with bytes that tell them apart.
    private func macFolder(_ sizes: [Int]) throws -> (url: URL, set: StoreManifest) {
        let url = try folder()
        var blocks: [StoreManifest.Block] = []
        for (index, size) in sizes.enumerated() {
            let file = "9-\(index)-0.gmk"
            try Data(repeating: UInt8(index + 1), count: size).write(to: url.appending(path: file))
            blocks.append(StoreManifest.Block(x: index, y: 0, file: file, bytes: Int64(size), builtAt: built))
        }
        let set = StoreManifest(
            formatVersion: 1, classifierVersion: 1, storageZoom: 13, blockZoom: 9, bands: ZoomBand.allCases,
            profile: "full", attribution: "© OpenStreetMap contributors", blocks: blocks
        )
        try set.jsonData().write(to: url.appending(path: "manifest.json"))
        return (url, set)
    }

    private func model(
        mac: URL, maps: MacMapBlocks, phone: InMemoryStore = InMemoryStore(),
        quietMapLimit: Int64 = MacUploadViewModel.mapBytesWithoutAsking,
        beforeConnecting: @escaping @Sendable () async -> Void = {}, breakingAfter: Int? = nil,
        wanted: WantedMapBlocks? = nil
    ) -> MacUploadViewModel {
        let receiver = LinkReceiver(inbox: LinkInbox(directory: mac.appending(path: "inbox")), store: InMemoryStore(), mapBlocksFolder: mac)
        let memory = MemoryConnector(receiver: receiver, beforeConnecting: beforeConnecting)
        let connector: any LinkConnecting = breakingAfter.map { BreakingConnector(base: memory, messages: $0) } ?? memory
        return MacUploadViewModel(
            secrets: MemorySecrets(), connector: connector,
            sender: LinkSender(store: phone, profile: { nil }, wanted: wanted), maps: maps,
            defaults: UserDefaults(suiteName: "maps-\(UUID().uuidString)")!, quietMapLimit: quietMapLimit
        )
    }

    @Test("Small maps are fetched unasked, in parts, and not again")
    func quiet() async throws {
        let mac = try macFolder([LinkMessage.mapBlockChunkBytes * 2 + 5, 10])
        let maps = MacMapBlocks(folder: try folder().appending(path: MacMapBlocks.name))
        let model = model(mac: mac.url, maps: maps)

        #expect(await model.pair(code: LinkPairingCode.generate().formatted, asOf: today))

        #expect(model.mapQuestion == nil)
        #expect(model.availableMaps == nil)
        #expect(model.mapsRevision == 1)
        #expect(model.status == .upToDate(today))
        for block in mac.set.blocks {
            #expect(try Data(contentsOf: maps.folder.appending(path: block.file)) == Data(contentsOf: mac.url.appending(path: block.file)))
        }
        #expect(maps.manifest()?.blocks.count == 2)
        #expect(maps.missing(from: mac.set).isEmpty)

        await model.check(asOf: today)
        #expect(model.mapsRevision == 1)
    }

    @Test("A missed block is fetched unasked while the rest is too big and asked about (MVP4-107)")
    func missed() async throws {
        let mac = try macFolder([100, 20, 40])
        let maps = MacMapBlocks(folder: try folder())
        let file = try folder().appending(path: "wanted.json")
        // The second fits the limit; the third doesn't fit what the second leaves.
        try JSONEncoder().encode([MapBlockPlace(x: 1, y: 0), MapBlockPlace(x: 2, y: 0)]).write(to: file)
        let model = model(
            mac: mac.url, maps: maps, quietMapLimit: 50, wanted: WantedMapBlocks(file: file, maps: maps))

        _ = await model.pair(code: LinkPairingCode.generate().formatted, asOf: today)

        #expect(maps.manifest()?.blocks.map(\.x) == [1])
        #expect(model.mapQuestion == MacUploadViewModel.MapDownload(blocks: 2, bytes: 140))
    }

    @Test("A block the Mac built again is missing again; one whose file is gone too")
    func rebuilt() async throws {
        let mac = try macFolder([10, 20])
        let maps = MacMapBlocks(folder: try folder())
        let model = model(mac: mac.url, maps: maps)
        _ = await model.pair(code: LinkPairingCode.generate().formatted, asOf: today)

        var newer = mac.set
        newer.blocks[0].builtAt = built.addingTimeInterval(60)
        #expect(maps.missing(from: newer).map(\.x) == [0])

        try FileManager.default.removeItem(at: maps.folder.appending(path: mac.set.blocks[1].file))
        #expect(maps.missing(from: mac.set).map(\.x) == [1])
    }

    @Test("A block set with a file outside its folder offers nothing")
    func outsideFolder() throws {
        var set = try macFolder([10]).set
        set.blocks[0].file = "../elsewhere.gmk"
        #expect(MacMapBlocks(folder: try folder()).missing(from: set).isEmpty)
    }

    @Test("Big maps are asked about; Not now holds until the app is opened again")
    func asking() async throws {
        let mac = try macFolder([10])
        // Say it is bigger than what is fetched unasked; the file itself stays small.
        var set = mac.set
        set.blocks[0].bytes = MacUploadViewModel.mapBytesWithoutAsking + 1
        try set.jsonData().write(to: mac.url.appending(path: "manifest.json"))
        let maps = MacMapBlocks(folder: try folder())
        let model = model(mac: mac.url, maps: maps)

        _ = await model.pair(code: LinkPairingCode.generate().formatted, asOf: today)
        #expect(model.mapQuestion == MacUploadViewModel.MapDownload(blocks: 1, bytes: set.blocks[0].bytes))

        model.declineMaps()
        await model.check(asOf: today)
        #expect(model.mapQuestion == nil)
        #expect(model.availableMaps != nil)

        model.appWasClosed()
        await model.check(asOf: today)
        #expect(model.mapQuestion != nil)
    }

    @Test("A block whose file doesn't match the Mac's list is passed over")
    func mismatch() async throws {
        let mac = try macFolder([10, 20])
        try Data(repeating: 9, count: 3).write(to: mac.url.appending(path: mac.set.blocks[0].file))
        let maps = MacMapBlocks(folder: try folder())
        let model = model(mac: mac.url, maps: maps)

        _ = await model.pair(code: LinkPairingCode.generate().formatted, asOf: today)

        #expect(maps.manifest()?.blocks.map(\.x) == [1])
        #expect(model.availableMaps?.blocks == 1)
        #expect(model.status == .upToDate(today))
    }

    @Test("The fetched blocks are one map in the library, opened anew when more arrive")
    func inLibrary() async throws {
        let mac = try macFolder([10])
        let maps = MacMapBlocks(folder: try folder().appending(path: MacMapBlocks.name, directoryHint: .isDirectory))
        let library = MapLibrary(root: try folder(), defaults: UserDefaults(suiteName: "maps-\(UUID().uuidString)")!)
        maps.show(in: library)
        #expect(library.maps.isEmpty)

        let incoming = try maps.incomingFile()
        try Data(repeating: 1, count: 10).write(to: incoming)
        try maps.add(mac.set.blocks[0], from: incoming, of: mac.set)
        maps.show(in: library)
        let first = library.allMapsKey
        maps.show(in: library)

        #expect(library.maps.map(\.name) == [MacMapBlocks.name])
        #expect(library.allMapsKey != first)
    }

    @Test("A connection that breaks keeps the blocks that arrived and nothing of the one under way")
    func broken() async throws {
        let mac = try macFolder([10, 20])
        let maps = MacMapBlocks(folder: try folder())
        // A check is answered in three messages; fetching breaks at the fifth, the second block's file.
        let model = model(mac: mac.url, maps: maps, breakingAfter: 4)

        _ = await model.pair(code: LinkPairingCode.generate().formatted, asOf: today)

        #expect(maps.manifest()?.blocks.map(\.x) == [0])
        #expect(!FileManager.default.fileExists(atPath: maps.folder.appending(path: "incoming.part").path))
        #expect(model.mapsRevision == 1)
        #expect(model.availableMaps?.blocks == 1)
        if case .failed = model.status {} else { Issue.record("the broken connection is reported") }
    }

    @Test("What is fetched unasked adds up until the app is opened again")
    func limit() async throws {
        let mac = try macFolder([20])
        let maps = MacMapBlocks(folder: try folder())
        let model = model(mac: mac.url, maps: maps, quietMapLimit: 25)
        _ = await model.pair(code: LinkPairingCode.generate().formatted, asOf: today)
        #expect(model.mapsRevision == 1)

        var more = mac.set
        try Data(repeating: 2, count: 10).write(to: mac.url.appending(path: "9-1-0.gmk"))
        more.blocks.append(StoreManifest.Block(x: 1, y: 0, file: "9-1-0.gmk", bytes: 10, builtAt: built))
        try more.jsonData().write(to: mac.url.appending(path: "manifest.json"))
        await model.check(asOf: today)
        #expect(model.mapQuestion?.bytes == 10)
        #expect(model.mapsRevision == 1)

        model.appWasClosed()
        model.mapQuestion = nil
        await model.check(asOf: today)
        #expect(model.mapsRevision == 2)
    }

    @Test("Download while the Mac is being looked at is done afterwards, without asking again")
    func downloadWhileBusy() async throws {
        let mac = try macFolder([10])
        let maps = MacMapBlocks(folder: try folder())
        let gate = LinkGate(), connections = Counter()
        // Holds the second connection: the check after pairing.
        let model = model(mac: mac.url, maps: maps, quietMapLimit: 0, beforeConnecting: {
            if await connections.next() == 2 { await gate.pass() }
        })
        _ = await model.pair(code: LinkPairingCode.generate().formatted, asOf: today)
        #expect(model.mapQuestion != nil)

        let check = Task { await model.check(asOf: today) }
        while await gate.arrivals == 0 { await Task.yield() }
        let download = model.acceptMaps(asOf: today)
        #expect(model.mapQuestion == nil)
        await download.value
        #expect(model.mapsRevision == 0)

        await gate.open()
        await check.value
        #expect(model.mapsRevision == 1)
        #expect(model.mapQuestion == nil)
    }

    @Test("Not now to the upload still fetches small maps")
    func uploadDeclined() async throws {
        let mac = try macFolder([10])
        let maps = MacMapBlocks(folder: try folder())
        let phone = InMemoryStore()
        try await phone.upsert([Activity(
            source: .healthKit(UUID()), sport: .running, start: today.addingTimeInterval(-86_400), duration: 1800,
            distanceMeters: 5000
        )])
        let model = model(mac: mac.url, maps: maps, phone: phone)
        _ = await model.pair(code: LinkPairingCode.generate().formatted, asOf: today)
        #expect(model.question != nil)
        #expect(model.mapsRevision == 0)

        await model.decline(asOf: today).value

        #expect(model.mapsRevision == 1)
        #expect(model.question == nil)
    }
}

private actor Counter {
    private var count = 0
    func next() -> Int {
        count += 1
        return count
    }
}

/// Connects like ``MemoryConnector``, but each connection is lost after this many messages from the Mac.
private struct BreakingConnector: LinkConnecting {
    let base: MemoryConnector
    let messages: Int

    func connect(key: Data) async throws -> any LinkChannel {
        BreakingChannel(base: try await base.connect(key: key), messages: messages)
    }
}

private final class BreakingChannel: LinkChannel {
    private let base: any LinkChannel
    private let left: Mutex<Int>

    init(base: any LinkChannel, messages: Int) {
        self.base = base
        left = Mutex(messages)
    }

    func send(_ data: Data) async throws { try await base.send(data) }

    func receive() async throws -> Data {
        let allowed = left.withLock { count -> Bool in
            count -= 1
            return count >= 0
        }
        guard allowed else { throw LinkError.connectionLost }
        return try await base.receive()
    }

    func close() { base.close() }
}
