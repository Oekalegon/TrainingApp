import Foundation
import Network
import Synchronization
import Testing
import TrainingCore
@testable import TrainingAppKit

/// One end of a connection within the test: what one end sends, the other receives.
struct MemoryLinkChannel: LinkChannel {
    let incoming: Pipe
    let outgoing: Pipe

    static func pair() -> (phone: MemoryLinkChannel, mac: MemoryLinkChannel) {
        let up = Pipe(), down = Pipe()
        return (MemoryLinkChannel(incoming: down, outgoing: up), MemoryLinkChannel(incoming: up, outgoing: down))
    }

    final class Pipe: Sendable {
        private let stream: AsyncStream<Data>
        private let continuation: AsyncStream<Data>.Continuation

        init() {
            (stream, continuation) = AsyncStream.makeStream()
        }

        func send(_ data: Data) { continuation.yield(data) }
        func close() { continuation.finish() }

        func next() async -> Data? {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next()
        }
    }

    func send(_ data: Data) async throws { outgoing.send(data) }

    func receive() async throws -> Data {
        guard let data = await incoming.next() else { throw LinkError.connectionLost }
        return data
    }

    func close() { outgoing.close() }
}

/// Connects to a receiver in the same process.
struct MemoryConnector: LinkConnecting {
    let receiver: LinkReceiver
    var failure: LinkError?
    var beforeConnecting: @Sendable () async -> Void = {}

    func connect(key: Data) async throws -> any LinkChannel {
        await beforeConnecting()
        if let failure { throw failure }
        let (phone, mac) = MemoryLinkChannel.pair()
        Task {
            try? await receiver.serve(mac)
            mac.close()
        }
        return phone
    }
}

final class MemorySecrets: LinkSecretStoring {
    private let data = Mutex<Data?>(nil)
    func read() throws -> Data? { data.withLock { $0 } }
    func write(_ new: Data?) throws { data.withLock { $0 = new } }
}

/// Holds the first caller back until opened.
actor LinkGate {
    private(set) var arrivals = 0
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func pass() async {
        arrivals += 1
        guard !isOpen else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

private struct NoSearch: LinkSearching {
    func stop() {}
}

/// Stands in for the Mac finding an iPhone.
private final class FoundChannels: Sendable {
    private let handler = Mutex<(@Sendable (any LinkChannel) async -> Void)?>(nil)
    func set(_ new: @escaping @Sendable (any LinkChannel) async -> Void) { handler.withLock { $0 = new } }
    func connect(_ channel: any LinkChannel) async { await handler.withLock { $0 }?(channel) }
}

@MainActor
@Suite("The direct link between iPhone and Mac (MAC-102, MAC-103)")
struct DirectLinkTests {
    private let today = Date(timeIntervalSince1970: 1_700_000_000)
    private let athlete = AthleteProfile.fixture()

    private func activity(daysAgo: Double, distance: Double = 5000, bpm: Double = 140) -> Activity {
        let start = today.addingTimeInterval(-daysAgo * 86_400)
        return Activity(
            source: .healthKit(UUID()), sport: .running, start: start, duration: 1800, distanceMeters: distance,
            heartRate: [HeartRateSample(time: start, bpm: bpm)]
        )
    }

    private func inbox() -> LinkInbox {
        LinkInbox(directory: FileManager.default.temporaryDirectory.appending(path: "link-\(UUID().uuidString)"))
    }

    private func sender(_ phone: InMemoryStore, profile: AthleteProfile? = nil) -> LinkSender {
        LinkSender(store: phone, profile: { profile }, asOf: today, routes: phone)
    }

    private func route(of activity: Activity) -> ActivityRoute {
        ActivityRoute(activityID: activity.id, points: (0..<3).map {
            RoutePoint(latitude: 52.09 + Double($0) * 0.001, longitude: 5.12, altitude: 2, timestamp: activity.start.addingTimeInterval(Double($0)))
        })
    }

    @discardableResult
    private func upload(_ sender: LinkSender, to receiver: LinkReceiver) async throws -> LinkSender.Pending {
        let (phone, mac) = MemoryLinkChannel.pair()
        let served = Task { try await receiver.serve(mac) }
        let sent = try await sender.upload(phone)
        try await served.value
        return sent
    }

    private func check(_ sender: LinkSender, against receiver: LinkReceiver) async throws -> LinkSender.Pending {
        let (phone, mac) = MemoryLinkChannel.pair()
        let served = Task { try await receiver.serve(mac) }
        let pending = try await sender.check(phone)
        try await served.value
        return pending
    }

    private func all(_ store: InMemoryStore) async throws -> [Activity] {
        try await store.activities(in: Date.distantPast...Date.distantFuture).sorted { $0.start < $1.start }
    }

    @Test("A code reads back as typed, however it is typed, and gives the same key")
    func pairingCode() throws {
        let code = LinkPairingCode.generate()
        #expect(code.formatted.count == 14)
        let typed = try #require(LinkPairingCode(typed: " " + code.formatted.lowercased() + " "))
        #expect(typed == code)
        #expect(typed.key() == code.key())
        #expect(code.key().count == 32)
        #expect(LinkPairingCode(typed: "oil0-0000-0000")?.value == "011000000000")
        #expect(LinkPairingCode(typed: "ABCD") == nil)
        #expect(LinkPairingCode(typed: "UUUU-UUUU-UUUU") == nil)
    }

    @Test("The first upload sends everything and the profile; the next one nothing")
    func firstUpload() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        let activities = (0..<25).map { activity(daysAgo: Double($0) * 20) }
        try await phone.upsert(activities)
        let receiver = LinkReceiver(inbox: inbox(), store: mac)
        let sender = sender(phone, profile: athlete)

        let sent = try await upload(sender, to: receiver)

        #expect(sent.activityIDs.count == 25)
        #expect(sent.sendsProfile)
        #expect(try await all(mac) == all(phone))
        #expect(await receiver.inbox.profile() == athlete)
        #expect(try await check(sender, against: receiver).isEmpty)
    }

    @Test("Changed and removed workouts follow; an old workout's samples alone aren't compared")
    func changes() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        var recent = activity(daysAgo: 3), old = activity(daysAgo: 400)
        let gone = activity(daysAgo: 5)
        try await phone.upsert([recent, old, gone])
        let receiver = LinkReceiver(inbox: inbox(), store: mac)
        let sender = sender(phone)
        try await upload(sender, to: receiver)

        recent.heartRate = [HeartRateSample(time: recent.start, bpm: 150)]
        old.heartRate = [HeartRateSample(time: old.start, bpm: 150)]
        try await phone.upsert([recent, old])
        try await phone.deleteActivity(id: gone.id)
        let pending = try await check(sender, against: receiver)
        #expect(pending.activityIDs == [recent.id])
        #expect(pending.removedIDs == [gone.id])

        old.distanceMeters = 6000
        try await phone.upsert([old])
        try await upload(sender, to: receiver)
        #expect(try await all(mac) == all(phone))
    }

    @Test("A workout that changed on the Mac is sent again: the Mac describes its own copy, not what was sent")
    func changedOnTheMac() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        var titled = activity(daysAgo: 1)
        titled.title = "Long trail run in snow"
        var old = activity(daysAgo: 400)
        old.title = "Old run"
        try await phone.upsert([titled, old])
        let receiver = LinkReceiver(inbox: inbox(), store: mac, now: { [today] in today })
        let sender = sender(phone)
        try await upload(sender, to: receiver)
        #expect(try await check(sender, against: receiver).isEmpty)

        // Something on the Mac wrote back copies without the titles.
        var untitled = titled, oldUntitled = old
        untitled.title = nil
        oldUntitled.title = nil
        try await mac.upsert([untitled, oldUntitled])

        // A recent one is compared in full; an old one only by what a list shows, as on the iPhone.
        #expect(try await check(sender, against: receiver).activityIDs == [titled.id])
        try await upload(sender, to: receiver)
        #expect(try await mac.activity(id: titled.id)?.title == "Long trail run in snow")
        #expect(try await check(sender, against: receiver).isEmpty)

        // Best efforts the Mac worked out differently are no change: each store works them out from the samples.
        var otherEfforts = try #require(try await mac.activity(id: titled.id))
        otherEfforts.bestEfforts = [BestEffort(distanceMeters: 1000, startOffset: 0, duration: 1)]
        #expect(ActivityDigest(otherEfforts) == ActivityDigest(titled))
    }

    @Test("Routes follow their workouts once, and leave the Mac with them (MAC-108)")
    func routes() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        let withRoute = activity(daysAgo: 2), without = activity(daysAgo: 3)
        try await phone.upsert([withRoute, without])
        try await phone.saveRoute(route(of: withRoute))
        let receiver = LinkReceiver(inbox: inbox(), store: mac, routes: mac)
        let sender = sender(phone)

        let sent = try await upload(sender, to: receiver)

        #expect(sent.routeIDs == [withRoute.id])
        #expect(try await mac.route(activityID: withRoute.id) == route(of: withRoute))
        #expect(try await check(sender, against: receiver).isEmpty)

        // A route found later for a workout the Mac already has goes on its own.
        try await phone.saveRoute(route(of: without))
        let later = try await check(sender, against: receiver)
        #expect(later.isOnlyExtras)
        #expect(later.routeIDs == [without.id])
        try await upload(sender, to: receiver)
        #expect(try await mac.activityIDsWithRoute() == [withRoute.id, without.id])

        try await phone.deleteActivity(id: withRoute.id)
        try await upload(sender, to: receiver)
        #expect(try await mac.activityIDsWithRoute() == [without.id])
    }

    @Test("A join's pieces and a dismissed overlap warning reach the Mac, and only when they changed (APP-78)")
    func annotations() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        let receiver = LinkReceiver(inbox: inbox(), store: mac)
        let first = activity(daysAgo: 1), second = activity(daysAgo: 1.02)
        let other = activity(daysAgo: 3), double = activity(daysAgo: 3)
        try await phone.upsert([first, second, other, double])
        let joined = try #require(Activity.joined(second, first))
        try await phone.saveJoin(joined, components: [second.id, first.id], replacing: [])
        try await phone.dismissOverlap(DismissedOverlap(other, double))
        let sender = sender(phone)

        try await upload(sender, to: receiver)

        #expect(await receiver.inbox.annotations().joins == [joined.id: [JoinedPart(second), JoinedPart(first)]])
        #expect(try await mac.dismissedOverlaps() == [DismissedOverlap(other, double)])
        #expect(try await check(sender, against: receiver).isEmpty, "nothing changed, nothing to send")

        // Splitting the join takes its pieces off the Mac's list.
        try await phone.unjoinActivity(id: joined.id)
        let later = try await check(sender, against: receiver)
        #expect(later.sendsAnnotations)
        try await upload(sender, to: receiver)
        #expect(await receiver.inbox.annotations().joins.isEmpty)
    }

    @Test("An older Mac's answer, without routes, reads as a version mismatch (MAC-108)")
    func olderMac() async throws {
        // What a version 1 Mac sends: the manifest without its `routes`.
        var json = try #require(try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(LinkMessage.manifest(version: 1, activities: [:], profile: nil, routes: [], courses: nil, annotations: nil))
        ) as? [String: [String: Any]])
        json["manifest"]?["routes"] = nil
        let old = try JSONSerialization.data(withJSONObject: json)
        guard case .manifest(let version, _, _, let routes, _, _) = try JSONDecoder().decode(LinkMessage.self, from: old) else {
            Issue.record("not a manifest")
            return
        }
        #expect(version == 1)
        #expect(routes == nil)

        let (phone, mac) = MemoryLinkChannel.pair()
        let oldMac = Task {
            _ = try await mac.receive()
            try await mac.send(old)
        }
        await #expect(throws: LinkError.versionMismatch) { try await sender(InMemoryStore()).upload(phone) }
        try await oldMac.value
    }

    @Test("Routes alone are sent without asking")
    func routesWithoutAsking() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        let workout = activity(daysAgo: 1)
        try await phone.upsert([workout])
        let receiver = LinkReceiver(inbox: inbox(), store: mac, routes: mac)
        try await upload(sender(phone), to: receiver)
        try await phone.saveRoute(route(of: workout))
        let model = uploadModel(phone: phone, connector: MemoryConnector(receiver: receiver))

        await model.pair(code: LinkPairingCode.generate().formatted)

        #expect(model.question == nil)
        #expect(try await mac.route(activityID: workout.id) != nil)
    }

    @Test("An iPhone without any workout removes nothing from the Mac")
    func emptyPhone() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        try await phone.upsert([activity(daysAgo: 1)])
        let receiver = LinkReceiver(inbox: inbox(), store: mac)
        try await upload(sender(phone), to: receiver)

        let pending = try await check(sender(InMemoryStore()), against: receiver)

        #expect(pending.removedIDs.isEmpty)
    }

    @Test("A workout the Mac lost is sent again")
    func lostOnMac() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        let one = activity(daysAgo: 1)
        try await phone.upsert([one])
        let receiver = LinkReceiver(inbox: inbox(), store: mac)
        try await upload(sender(phone), to: receiver)
        try await mac.deleteActivity(id: one.id)

        #expect(try await check(sender(phone), against: receiver).activityIDs == [one.id])
    }

    private func uploadModel(
        phone: InMemoryStore, connector: MemoryConnector, secrets: MemorySecrets = MemorySecrets()
    ) -> MacUploadViewModel {
        MacUploadViewModel(
            secrets: secrets, connector: connector, sender: sender(phone),
            defaults: UserDefaults(suiteName: "link-\(UUID().uuidString)")!
        )
    }

    @Test("Pairing asks before the first upload; Not now holds until the app is opened again")
    func asking() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        try await phone.upsert([activity(daysAgo: 1)])
        let model = uploadModel(phone: phone, connector: MemoryConnector(receiver: LinkReceiver(inbox: inbox(), store: mac)))

        #expect(await model.pair(code: LinkPairingCode.generate().formatted))
        #expect(model.isPaired)
        #expect(model.question?.workouts == 1)
        #expect(try await all(mac).isEmpty)

        model.decline()
        await model.check(asOf: today)
        #expect(model.question == nil)

        model.appWasClosed()
        await model.check(asOf: today)
        #expect(model.question != nil)

        await model.upload(asOf: today)
        #expect(model.question == nil)
        #expect(model.status == .upToDate(today))
        #expect(try await all(mac).count == 1)
    }

    @Test("Uploading without asking sends at once")
    func automatic() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        try await phone.upsert([activity(daysAgo: 1)])
        let model = uploadModel(phone: phone, connector: MemoryConnector(receiver: LinkReceiver(inbox: inbox(), store: mac)))
        model.uploadsWithoutAsking = true

        await model.pair(code: LinkPairingCode.generate().formatted)

        #expect(model.question == nil)
        #expect(try await all(mac).count == 1)
    }

    @Test("Many removals are asked about, also when uploading without asking")
    func manyRemovals() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        let many = (0..<30).map { activity(daysAgo: Double($0)) }
        try await phone.upsert(many)
        let model = uploadModel(phone: phone, connector: MemoryConnector(receiver: LinkReceiver(inbox: inbox(), store: mac)))
        model.uploadsWithoutAsking = true
        await model.pair(code: LinkPairingCode.generate().formatted, asOf: today)
        #expect(try await all(mac).count == 30)

        for removed in many.prefix(25) { try await phone.deleteActivity(id: removed.id) }
        await model.check(asOf: today)

        #expect(model.question?.removals == 25)
        #expect(try await all(mac).count == 30)
        await model.upload(asOf: today)
        #expect(try await all(mac).count == 5)
    }

    @Test("A check asked for while another runs follows it")
    func checkWhileBusy() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        let gate = LinkGate()
        var connector = MemoryConnector(receiver: LinkReceiver(inbox: inbox(), store: mac))
        connector.beforeConnecting = { await gate.pass() }
        let secrets = MemorySecrets()
        try secrets.write(Data(repeating: 1, count: 32))
        let model = uploadModel(phone: phone, connector: connector, secrets: secrets)

        let first = Task { await model.check(asOf: today) }
        while await gate.arrivals == 0 { await Task.yield() }
        await model.check(asOf: today)
        await gate.open()
        await first.value

        #expect(await gate.arrivals == 2)
    }

    @Test("A Mac that may not use the local network says so until it may; a stopped search can be retried")
    func searchProblems() async throws {
        let link = MacLinkViewModel(
            secrets: MemorySecrets(), receiver: LinkReceiver(inbox: inbox(), store: InMemoryStore()),
            makeSearch: { _, _, _ in NoSearch() }
        )
        await link.start()

        link.searchChanged(.blocked)
        #expect(link.errorMessage == LinkError.noPermission.localizedDescription)
        #expect(!link.canRetry)
        link.searchChanged(nil)
        #expect(link.errorMessage == nil)

        link.searchChanged(.stopped("gone"))
        #expect(link.canRetry)
        await link.start()
        #expect(link.errorMessage == nil)
    }

    @Test("A refused code doesn't pair; a Mac that isn't there is passed over silently")
    func failures() async throws {
        let receiver = LinkReceiver(inbox: inbox(), store: InMemoryStore())
        let refused = uploadModel(phone: InMemoryStore(), connector: MemoryConnector(receiver: receiver, failure: .refused))
        #expect(await refused.pair(code: LinkPairingCode.generate().formatted) == false)
        #expect(!refused.isPaired)
        #expect(refused.status == .failed(LinkError.refused.localizedDescription))
        #expect(await refused.pair(code: "nonsense") == false)

        let secrets = MemorySecrets()
        try secrets.write(Data(repeating: 1, count: 32))
        let away = uploadModel(
            phone: InMemoryStore(), connector: MemoryConnector(receiver: receiver, failure: .notFound), secrets: secrets
        )
        await away.check(asOf: today)
        #expect(away.status == .idle)
        away.forget()
        #expect(!away.isPaired)
        #expect(try secrets.read() == nil)
    }

    @Test("Over a real connection the right key transfers, and another key is turned away")
    func network() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        try await phone.upsert((0..<15).map { activity(daysAgo: Double($0)) })
        let receiver = LinkReceiver(inbox: inbox(), store: mac)
        let key = LinkPairingCode.generate().key()
        // The iPhone listens and sends; the Mac connects and receives.
        let (arrivals, arrival) = AsyncStream<any LinkChannel>.makeStream()
        let refusals = Mutex(0)
        let listener = try LinkListener(
            key: key, onFailedHandshake: { refusals.withLock { $0 += 1 } }, onChannel: { arrival.yield($0) }
        )
        let endpoint = try await endpoint(of: listener)
        defer { listener.stop() }

        await #expect(throws: LinkError.self) {
            _ = try await NetworkLinkChannel.connect(
                to: endpoint, key: LinkPairingCode.generate().key(), connectTimeout: .seconds(3)
            )
        }

        let macSide = Task {
            let channel = try await NetworkLinkChannel.connect(to: endpoint, key: key)
            try await receiver.serve(channel)
            channel.close()
        }
        var iterator = arrivals.makeAsyncIterator()
        let channel = try #require(await iterator.next())
        try await sender(phone, profile: athlete).upload(channel)
        try await macSide.value
        channel.close()

        #expect(try await all(mac) == all(phone))
        #expect(await receiver.inbox.profile() == athlete)
        #expect(refusals.withLock { $0 } == 1)
    }

    private func endpoint(of listener: LinkListener) async throws -> NWEndpoint {
        let port = try await listener.startAndWaitForPort()
        return .hostPort(host: "127.0.0.1", port: try #require(NWEndpoint.Port(rawValue: port)))
    }

    @Test("The Mac shows a code until an iPhone is reached; unpairing makes a new one")
    func macPairing() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        try await phone.upsert([activity(daysAgo: 1)])
        let found = FoundChannels()
        let changes = Mutex<[LinkReceiver.Summary]>([])
        let suite = "macPairing-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let link = MacLinkViewModel(
            secrets: MemorySecrets(), receiver: LinkReceiver(inbox: inbox(), store: mac),
            makeSearch: { _, _, onChannel in
                found.set(onChannel)
                return NoSearch()
            },
            onChange: { summary in changes.withLock { $0.append(summary) } }, now: { today }, defaults: defaults
        )
        await link.start()
        let code = try #require(link.code)
        #expect(!link.isPaired)

        let (phoneSide, macSide) = MemoryLinkChannel.pair()
        let served = Task { await found.connect(macSide) }
        try await sender(phone).upload(phoneSide)
        await served.value

        #expect(link.isPaired)
        #expect(link.code == nil)
        #expect(link.lastUpload != nil)
        // For the Training server (KIT-25).
        #expect(defaults.object(forKey: MacLinkViewModel.lastLinkedKey) as? Date == today)
        #expect(changes.withLock { $0 } == [LinkReceiver.Summary(received: 1)])

        await link.unpair()
        #expect(!link.isPaired)
        #expect(link.code != nil)
        #expect(link.code != code)
    }

    @Test("A session that breaks off doesn't count as heard from the iPhone (KIT-25)")
    func brokenSession() async throws {
        let found = FoundChannels()
        let suite = "brokenSession-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let link = MacLinkViewModel(
            secrets: MemorySecrets(), receiver: LinkReceiver(inbox: inbox(), store: InMemoryStore()),
            makeSearch: { _, _, onChannel in
                found.set(onChannel)
                return NoSearch()
            },
            defaults: defaults
        )
        await link.start()
        let (phone, mac) = MemoryLinkChannel.pair()
        let served = Task { await found.connect(mac) }

        try await phone.send(.hello(version: LinkMessage.version))
        _ = try await phone.receiveMessage()
        phone.close()
        await served.value

        #expect(link.errorMessage != nil)
        #expect(defaults.object(forKey: MacLinkViewModel.lastLinkedKey) == nil)
    }

    @Test("A session that only asks for maps is passed on, and no more of it than the limit (MVP4-107)")
    func onlyAsks() async throws {
        let found = FoundChannels()
        let changes = Mutex<[LinkReceiver.Summary]>([])
        let link = MacLinkViewModel(
            secrets: MemorySecrets(), receiver: LinkReceiver(inbox: inbox(), store: InMemoryStore()),
            makeSearch: { _, _, onChannel in
                found.set(onChannel)
                return NoSearch()
            }
        ) { summary in changes.withLock { $0.append(summary) } }
        await link.start()
        let (phone, mac) = MemoryLinkChannel.pair()
        let served = Task { await found.connect(mac) }
        let places = (0...LinkReceiver.mostWantedBlocks).map { MapBlockPlace(x: $0, y: 0) }

        try await phone.send(.hello(version: LinkMessage.version))
        _ = try await phone.receiveMessage()
        try await phone.send(.wantMapBlocks(places))
        _ = try await phone.receiveMessage()
        try await phone.send(.finish)
        _ = try await phone.receiveMessage()
        await served.value

        #expect(changes.withLock { $0.map(\.wantedBlocks.count) } == [LinkReceiver.mostWantedBlocks])
        #expect(link.lastUpload == nil)
    }

    @Test("A profile from the iPhone gives the Mac a new model on the same month")
    func session() async throws {
        let stores: @MainActor () async throws -> TrainingModel = {
            let store = InMemoryStore()
            return TrainingModel(
                stores: StoreSet(
                    activityStore: store, planStore: store, workoutStore: store,
                    cycleStore: store, raceStore: store, athleteStore: store, trainingPlanStore: store
                ),
                athlete: .fixture()
            )
        }
        let session = PlanningSession(makeModel: stores)
        await session.open(asOf: today)
        guard case .ready(let first) = session.state else { return #expect(Bool(false)) }
        await first.showMonth(offset: 2, asOf: today)

        await session.received(LinkReceiver.Summary(received: 1), asOf: today)
        guard case .ready(let same) = session.state else { return #expect(Bool(false)) }
        #expect(same === first)

        await session.received(LinkReceiver.Summary(profileChanged: true), asOf: today)
        guard case .ready(let next) = session.state else { return #expect(Bool(false)) }
        #expect(next !== first)
        #expect(next.month == first.month)
    }
}
