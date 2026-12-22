import FeatureStore
import Foundation
import Observation
import Synchronization
import TrainingCore

/// The iPhone's side of the direct link (MAC-102, MAC-103): pairing with the Mac, and sending it the
/// completed workouts when the athlete agrees.
///
/// Each time the app is opened it looks for the paired Mac. If the Mac lacks something, the athlete is
/// asked (``question``), unless they chose to upload without asking. "Not now" holds until the app is
/// opened again.
///
/// It also fetches the map blocks the Mac has built and the iPhone lacks (MVP4-106), after the upload: quietly up
/// to ``mapBytesWithoutAsking`` each time the app is opened, and above that it asks (``mapQuestion``).
@Observable
@MainActor
public final class MacUploadViewModel {
    /// What the link is doing, or how it last ended.
    public enum Status: Equatable, Sendable {
        case idle
        case searching
        case uploading(sent: Int, total: Int)
        /// Fetching map blocks from the Mac, in bytes.
        case fetchingMaps(received: Int64, total: Int64)
        case upToDate(Date)
        case failed(String)
    }

    /// What the athlete is asked about.
    public struct Question: Identifiable, Equatable, Sendable {
        public let id = UUID()
        /// New and changed workouts.
        public let workouts: Int
        /// Workouts to remove from the Mac.
        public let removals: Int
        public let sendsProfile: Bool
    }

    /// Map blocks the Mac has and the iPhone lacks.
    public struct MapDownload: Equatable, Sendable {
        public let blocks: Int
        public let bytes: Int64
    }

    private static let automaticKey = "macUploadsWithoutAsking"
    /// Removing more workouts than this from the Mac is asked about, also when uploading without asking:
    /// an iPhone set up anew, with only part of its history, mustn't empty the Mac unnoticed.
    static let removalsWithoutAsking = 20
    /// How much of the Mac's maps is fetched without asking, each time the app is opened (decided 2026-12-07).
    static let mapBytesWithoutAsking: Int64 = 200_000_000

    public private(set) var isPaired = false
    public private(set) var status = Status.idle
    public var question: Question?
    /// Set when the maps to fetch are too big to fetch unasked.
    public var mapQuestion: MapDownload?
    /// The maps that could be fetched, also after "Not now".
    public private(set) var availableMaps: MapDownload?
    /// Goes up when blocks have arrived, so the map can open them.
    public private(set) var mapsRevision = 0
    /// Goes up when the comparison with the Mac added, changed or deleted courses here (MAC-108), so the app reloads them.
    public private(set) var coursesRevision = 0
    /// Goes up when height grids have arrived (IOS-163), so the courses that lack heights get them.
    public private(set) var heightsRevision = 0
    /// The courses as last seen here, by id and last change; `nil` before the first sighting and after courses came
    /// from the Mac, so that loading them isn't taken for a change made here (IOS-160).
    private var seenCourses: [UUID: Date]?
    public var uploadsWithoutAsking: Bool {
        didSet { defaults.set(uploadsWithoutAsking, forKey: Self.automaticKey) }
    }

    public var isBusy: Bool {
        switch status {
        case .searching, .uploading, .fetchingMaps: true
        default: false
        }
    }

    private let secrets: any LinkSecretStoring
    private let connector: any LinkConnecting
    private let sender: LinkSender
    private let defaults: UserDefaults
    private var key: Data?
    /// Set by "Not now"; cleared when the app goes to the background.
    private var wasDeclined = false
    private var isWorking = false
    /// A check was asked for while another exchange ran; it follows.
    private var isCheckRequested = false

    public var isUploading: Bool {
        if case .uploading = status { return true }
        return false
    }

    /// Whether something is on its way between the two, which a locked iPhone would end.
    public var isTransferring: Bool {
        switch status {
        case .uploading, .fetchingMaps: true
        default: false
        }
    }

    /// Where the Mac's blocks are kept; `nil` fetches none.
    let maps: MacMapBlocks?
    /// The Mac's block set as the last check found it.
    private var macBlocks: StoreManifest?
    /// Where the height grids are kept (IOS-163); `nil` fetches none.
    let heights: HeightFiles?
    /// The Mac's height grids as the last check found them.
    private var macHeights: [HeightFile] = []
    /// Fetched without asking since the app was opened.
    private var quietMapBytes: Int64 = 0
    private var wereMapsDeclined = false
    /// The athlete asked for the maps while another exchange ran; they follow.
    private var isDownloadRequested = false
    /// ``mapBytesWithoutAsking``, smaller in tests.
    private let quietMapLimit: Int64

    init(
        secrets: any LinkSecretStoring, connector: any LinkConnecting, sender: LinkSender, maps: MacMapBlocks? = nil,
        heights: HeightFiles? = nil, defaults: UserDefaults = .standard,
        quietMapLimit: Int64 = MacUploadViewModel.mapBytesWithoutAsking
    ) {
        self.quietMapLimit = quietMapLimit
        self.maps = maps
        self.heights = heights
        self.secrets = secrets
        self.connector = connector
        self.sender = sender
        self.defaults = defaults
        uploadsWithoutAsking = defaults.bool(forKey: Self.automaticKey)
        isPaired = (try? secrets.read()) != nil
    }

    /// Pairs with the Mac showing `typed`: connects once to prove the code right, then keeps the key.
    ///
    /// - Returns: Whether pairing worked.
    @discardableResult
    public func pair(code typed: String, asOf today: Date = .now) async -> Bool {
        guard let code = LinkPairingCode(typed: typed) else {
            status = .failed("The code has \(LinkPairingCode.length) letters and digits, as the Mac shows it.")
            return false
        }
        let paired = await work {
            let key = await Task.detached { code.key() }.value
            let pending = try await session(key: key) { try await current(asOf: today).check($0) }
            try secrets.write(key)
            self.key = key
            isPaired = true
            return pending
        }
        guard let paired else { return false }
        await offer(paired, asOf: today)
        await runRequested(asOf: today)
        return true
    }

    /// Forgets the Mac. What it received stays on it.
    public func forget() {
        guard !isWorking else { return }
        do {
            try secrets.write(nil)
            key = nil
            isPaired = false
            question = nil
            mapQuestion = nil
            availableMaps = nil
            macBlocks = nil
            isDownloadRequested = false
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Looks for the Mac and, if it lacks something, uploads or asks. Called when the app is opened and
    /// when new workouts have arrived. Says nothing when the Mac isn't there.
    public func check(asOf today: Date = .now) async {
        guard isPaired, !wasDeclined, question == nil else { return }
        // Workouts may have arrived since the running exchange compared: look again after it.
        guard !isWorking else {
            isCheckRequested = true
            return
        }
        isCheckRequested = false
        let pending = await work(quietIfAway: true) {
            let key = try storedKey()
            return try await session(key: key) { try await current(asOf: today).check($0) }
        }
        if let pending { await offer(pending, asOf: today) }
        await runRequested(asOf: today)
    }

    /// The athlete answered "Not now": asked again the next time the app is opened. It is the upload they turned
    /// down, so maps small enough to fetch unasked are still fetched.
    ///
    /// - Returns: That fetching, for tests to wait on.
    @discardableResult
    public func decline(asOf today: Date = .now) -> Task<Void, Never> {
        question = nil
        wasDeclined = true
        return Task {
            // "Hide" during an upload: the maps follow when it ends.
            guard !isWorking, let download = missingMaps() else { return }
            if fitsQuietly(download) {
                quietMapBytes += await fetchMaps(asOf: today)
            } else {
                await fetchMissedQuietly(asOf: today)
            }
        }
    }

    /// The app left the screen.
    public func appWasClosed() {
        wasDeclined = false
        wereMapsDeclined = false
        quietMapBytes = 0
        isDownloadRequested = false
    }

    /// "Not now" to the maps: asked again the next time the app is opened.
    public func declineMaps() {
        mapQuestion = nil
        wereMapsDeclined = true
    }

    /// "Download" to the maps' question. The question is gone when this returns, so that the alert closing is not
    /// taken for "Not now".
    ///
    /// - Returns: The download, for tests to wait on.
    @discardableResult
    public func acceptMaps(asOf today: Date = .now) -> Task<Void, Never> {
        mapQuestion = nil
        return Task { await downloadMaps(asOf: today) }
    }

    /// Fetches the maps the iPhone lacks: the athlete agreed, or asked for them. While another exchange runs they
    /// are fetched after it.
    public func downloadMaps(asOf today: Date = .now) async {
        mapQuestion = nil
        guard !isWorking else {
            isDownloadRequested = true
            return
        }
        _ = await fetchMaps(asOf: today)
        await runRequested(asOf: today)
    }

    private func fitsQuietly(_ download: MapDownload) -> Bool {
        quietMapBytes + download.bytes <= quietMapLimit
    }

    private func offerMaps(asOf today: Date) async {
        // The heights of the blocks here first: small, and not asked about (IOS-163).
        await fetchHeights(asOf: today)
        // Already asked for: ``runRequested(asOf:)`` fetches them.
        guard !isDownloadRequested, let download = missingMaps() else { return }
        if fitsQuietly(download) {
            quietMapBytes += await fetchMaps(asOf: today)
            return
        }
        await fetchMissedQuietly(asOf: today)
        guard !isDownloadRequested, !wereMapsDeclined, let rest = missingMaps() else { return }
        mapQuestion = rest
    }

    /// Fetches, without asking, the missed blocks that fit what is left of the limit (MVP4-107): a workout was opened
    /// for them, so they don't wait for the answer about all the rest.
    private func fetchMissedQuietly(asOf today: Date) async {
        guard let maps, let set = macBlocks, let places = await sender.wanted?.blocks(), !places.isEmpty else { return }
        let wanted = Set(places)
        var left = quietMapLimit - quietMapBytes
        var fitting: [StoreManifest.Block] = []
        for block in maps.missing(from: set)
        where wanted.contains(MapBlockPlace(x: block.x, y: block.y)) && block.bytes <= left {
            fitting.append(block)
            left -= block.bytes
        }
        guard !fitting.isEmpty else { return }
        quietMapBytes += await fetchMaps(fitting, asOf: today)
    }

    /// Works out ``availableMaps``.
    @discardableResult
    private func missingMaps() -> MapDownload? {
        let missing = macBlocks.flatMap { maps?.missing(from: $0) } ?? []
        availableMaps = missing.isEmpty
            ? nil : MapDownload(blocks: missing.count, bytes: missing.reduce(0) { $0 + $1.bytes })
        return availableMaps
    }

    /// - Parameter blocks: The blocks to fetch; all that are missing when `nil`.
    /// - Returns: The bytes of the blocks that were stored.
    private func fetchMaps(_ blocks: [StoreManifest.Block]? = nil, asOf today: Date) async -> Int64 {
        guard isPaired, let maps, let set = macBlocks else { return 0 }
        let missing = blocks ?? maps.missing(from: set)
        guard !missing.isEmpty else { return 0 }
        let total = missing.reduce(0) { $0 + $1.bytes }
        let stored = LinkByteCount()
        let fetched: Void? = await work {
            let key = try storedKey()
            try await session(key: key) { channel in
                status = .fetchingMaps(received: 0, total: total)
                try await current(asOf: today).fetch(
                    missing, of: set, into: maps, on: channel,
                    progress: { [weak self] received in await self?.show(received: received, of: total) },
                    added: { stored.add($0) }
                )
            }
        }
        // What arrived before a broken connection counts too.
        if stored.value > 0 { mapsRevision += 1 }
        missingMaps()
        // The heights of the blocks that just came.
        if stored.value > 0 { await fetchHeights(asOf: today) }
        // With an upload still to be decided on, the Mac is not up to date.
        if fetched != nil { status = question == nil ? .upToDate(today) : .idle }
        return stored.value
    }

    /// The height grids of the blocks here that the Mac has and this iPhone hasn't (IOS-163).
    func missingHeights() -> [HeightFile] {
        guard let heights, let blocks = maps?.manifest()?.blocks else { return [] }
        return heights.missing(from: macHeights, blocks: Set(blocks.map { MapBlockPlace(x: $0.x, y: $0.y) }))
    }

    /// Fetches the missing height grids without asking (IOS-163): one or two megabytes a block, against tens for the
    /// block itself, which was asked about.
    private func fetchHeights(asOf today: Date) async {
        guard isPaired, let maps, let heights, let set = macBlocks else { return }
        let missing = missingHeights()
        guard !missing.isEmpty else { return }
        let before = Set(heights.list())
        _ = await work {
            let key = try storedKey()
            try await session(key: key) { channel in
                try await current(asOf: today).fetch([], of: set, into: maps, on: channel, heights: missing, into: heights)
            }
        }
        // What arrived before a broken connection counts too.
        if Set(heights.list()) != before { heightsRevision += 1 }
        if status == .searching || status == .idle { status = question == nil ? .upToDate(today) : .idle }
    }

    /// Sends the Mac everything it lacks. A question stays up while this runs, and when it fails.
    public func upload(asOf today: Date = .now) async {
        guard isPaired else { return }
        let sent: LinkSender.Pending? = await work {
            let key = try storedKey()
            return try await session(key: key) { channel in
                try await current(asOf: today).upload(channel) { [weak self] sent, total in
                    await self?.show(sent: sent, of: total)
                }
            }
        }
        guard let sent else { return }
        if sent.coursesChangedHere > 0 { coursesFromMac() }
        status = .upToDate(today)
        question = nil
        await offerMaps(asOf: today)
        await runRequested(asOf: today)
    }

    /// The app's courses as they are now (IOS-160). A course added, changed or deleted here goes to the Mac at once, which
    /// then builds its map first; the first list seen, and the first after courses came from the Mac, is only noted. An
    /// empty list before any is seen is the model before its first load, so the list that load brings is the first one:
    /// the very first course of all goes at the next check instead.
    ///
    /// - Parameter canCheck: Whether the app is on screen, where the Mac may be looked for.
    public func coursesChanged(_ courses: [CourseSummary], canCheck: Bool = true, asOf today: Date = .now) async {
        let now = Dictionary(courses.map { ($0.id, $0.modifiedAt) }, uniquingKeysWith: { first, _ in first })
        let previous = seenCourses
        guard previous != nil || !now.isEmpty else { return }
        seenCourses = now
        guard canCheck, let previous, previous != now else { return }
        await check(asOf: today)
    }

    private func coursesFromMac() {
        coursesRevision += 1
        seenCourses = nil
    }

    /// What was asked for while another exchange ran: the maps, then another look.
    private func runRequested(asOf today: Date) async {
        if isDownloadRequested, !isWorking {
            isDownloadRequested = false
            _ = await fetchMaps(asOf: today)
        }
        guard isCheckRequested, !isWorking else { return }
        isCheckRequested = false
        await check(asOf: today)
    }

    private func offer(_ pending: LinkSender.Pending, asOf today: Date) async {
        if pending.coursesChangedHere > 0 { coursesFromMac() }
        macBlocks = pending.mapBlocks
        macHeights = pending.heights
        missingMaps()
        if pending.isEmpty {
            status = .upToDate(today)
            await offerMaps(asOf: today)
        } else if pending.isOnlyExtras || (uploadsWithoutAsking && pending.removedIDs.count <= Self.removalsWithoutAsking) {
            await upload(asOf: today)
        } else {
            status = .idle
            question = Question(
                workouts: pending.activityIDs.count, removals: pending.removedIDs.count, sendsProfile: pending.sendsProfile
            )
        }
    }

    private func current(asOf today: Date) -> LinkSender {
        var sender = sender
        sender.asOf = today
        return sender
    }

    private func storedKey() throws -> Data {
        if let key { return key }
        guard let stored = try secrets.read() else { throw LinkError.refused }
        key = stored
        return stored
    }

    private func session<Value>(key: Data, _ body: (any LinkChannel) async throws -> Value) async throws -> Value {
        let channel = try await connector.connect(key: key)
        defer { channel.close() }
        return try await body(channel)
    }

    /// One exchange at a time, with its outcome in ``status``.
    private func work<Value>(quietIfAway: Bool = false, _ body: () async throws -> Value) async -> Value? {
        guard !isWorking else { return nil }
        isWorking = true
        defer { isWorking = false }
        status = .searching
        do {
            let value = try await body()
            status = .idle
            return value
        } catch LinkError.notFound where quietIfAway {
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
        return nil
    }

    private func show(sent: Int, of total: Int) {
        status = .uploading(sent: sent, total: total)
    }

    /// Progress that arrives after the fetch ended is dropped.
    private func show(received: Int64, of total: Int64) {
        guard case .fetchingMaps = status else { return }
        status = .fetchingMaps(received: received, total: total)
    }
}

/// Bytes counted from outside the main actor.
private final class LinkByteCount: Sendable {
    private let count = Mutex<Int64>(0)
    var value: Int64 { count.withLock { $0 } }
    func add(_ bytes: Int64) { count.withLock { $0 += bytes } }
}
