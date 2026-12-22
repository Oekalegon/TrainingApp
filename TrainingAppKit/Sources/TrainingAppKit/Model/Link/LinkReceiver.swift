import FeatureStore
import Foundation
import TrainingCore

/// The Mac's end of one session (MAC-103): answers the iPhone and stores what it sends.
///
/// Completed workouts go straight into the activity store, which on the Mac, as on the iPhone, is not
/// synced to iCloud. Nothing here writes synced data.
struct LinkReceiver: Sendable {
    /// What a session changed, also when it broke off.
    struct Summary: Equatable, Sendable {
        var received = 0
        var removed = 0
        var profileChanged = false
        /// Whether the joins or dismissed warnings changed (APP-78). They change no workout, so not ``changedSomething``.
        var annotationsChanged = false
        /// Routes stored (MAC-108).
        var routes = 0
        /// Courses stored or deleted here (MAC-108). They change no workout, so not ``changedSomething``.
        var courses = 0
        /// Map blocks sent to the iPhone (MVP4-106). They change nothing here.
        var sentMapBlocks = 0
        /// Map blocks the iPhone asked to have built first (MVP4-107). They change no data.
        var wantedBlocks: Set<MapBlockPlace> = []
        var changedSomething: Bool { received > 0 || removed > 0 || profileChanged || routes > 0 }
        /// Whether the calendar shows something new: what changed, or the courses.
        var changesWhatIsShown: Bool { changedSomething || annotationsChanged || courses > 0 }
    }

    let inbox: LinkInbox
    let store: any ActivityStore
    /// Where routes go (MAC-108), local-only like the workouts; `nil` keeps none.
    var routes: (any RouteStore)? = nil
    /// The folder of the Mac's block set (MVP4-106); `nil` offers no maps.
    var mapBlocksFolder: URL? = nil
    /// Where courses go (MAC-108), local-only; `nil` keeps none.
    var courses: (any CourseStore)? = nil
    /// The height grids of the Mac's blocks (IOS-163); `nil` offers none.
    var heights: HeightFiles? = nil
    /// Today, for which workouts the manifest describes in full.
    var now: @Sendable () -> Date = { .now }

    /// The most blocks one message asks for; far more than years of training in new places need.
    static let mostWantedBlocks = 2_000

    /// Serves the session on `channel` until the iPhone finishes.
    ///
    /// - Parameter progress: Called after each stored message with the session's changes so far.
    /// - Throws: When the connection or the storing fails; what was stored before stays.
    func serve(_ channel: any LinkChannel, progress: @Sendable (Summary) async -> Void = { _ in }) async throws {
        guard case .hello(let version) = try await channel.receiveMessage() else { throw LinkError.unexpectedMessage }
        try await channel.send(.manifest(
            version: LinkMessage.version, activities: try await manifest(), profile: await inbox.profile(),
            routes: try await routeManifest(), courses: try await courseManifest(), annotations: await inbox.annotations()
        ))
        guard version == LinkMessage.version else { throw LinkError.versionMismatch }
        var summary = Summary()
        while true {
            switch try await channel.receiveMessage() {
            case .activities(let linked):
                try await store.upsert(linked.map(\.activity))
                try await inbox.record(linked)
                summary.received += linked.count
            case .annotations(let annotations):
                // Into the store, so that the model's overlap warnings leave them out; there is no taking one back.
                for dismissed in annotations.dismissedOverlaps { try await store.dismissOverlap(dismissed) }
                try await inbox.save(annotations)
                summary.annotationsChanged = true
            case .remove(let ids):
                for id in ids {
                    try await store.deleteActivity(id: id)
                    try await routes?.deleteRoute(activityID: id)
                }
                try await inbox.forget(ids)
                summary.removed += ids.count
            case .routes(let received):
                if let routes {
                    for route in received { try await routes.saveRoute(route) }
                    summary.routes += received.count
                }
            case .courses(let received):
                if let courses {
                    for course in received { try await courses.saveCourse(course) }
                    summary.courses += received.count
                }
            case .deleteCourses(let deletions):
                if let courses {
                    for deletion in deletions { try await courses.deleteCourse(id: deletion.id, at: deletion.deletedAt) }
                    summary.courses += deletions.count
                }
            // Answered with the courses, not with `done`.
            case .sendCourses(let ids):
                var found: [Course] = []
                for id in ids.prefix(CourseSync.batchSize) {
                    if let course = try await courses?.course(id: id) { found.append(course) }
                }
                try await channel.send(.courseList(found))
                continue
            case .profile(let profile):
                try await inbox.save(profile)
                summary.profileChanged = true
            case .wantMapBlocks(let places):
                summary.wantedBlocks.formUnion(places.prefix(Self.mostWantedBlocks))
            // Map blocks go the other way: each is answered with what was asked for, not with `done`.
            case .listMapBlocks:
                try await channel.send(.mapBlocks(mapBlocks()))
                continue
            case .sendMapBlock(let x, let y):
                if try await sendMapBlock(x: x, y: y, on: channel) {
                    summary.sentMapBlocks += 1
                    await progress(summary)
                }
                continue
            case .listHeights:
                try await channel.send(.heightList(heights?.list() ?? []))
                continue
            case .sendHeights(let x, let y):
                try await sendHeights(x: x, y: y, on: channel)
                continue
            case .finish:
                try await channel.send(.done)
                return
            case .hello, .manifest, .mapBlocks, .mapBlock, .courseList, .heightList, .heights, .done:
                throw LinkError.unexpectedMessage
            }
            await progress(summary)
            try await channel.send(.done)
        }
    }

    /// The block set as the iPhone needs it: no coarse levels (they aren't sent) and no source files. `nil` while
    /// there is none, also when it can't be read.
    private func mapBlocks() -> StoreManifest? {
        guard let folder = mapBlocksFolder,
              let data = try? Data(contentsOf: folder.appending(path: "manifest.json")),
              var manifest = try? StoreManifest(json: data) else { return nil }
        manifest.levels = []
        for index in manifest.blocks.indices { manifest.blocks[index].sources = [] }
        return manifest
    }

    /// Sends one block's file in parts.
    ///
    /// - Returns: Whether the Mac had the block.
    private func sendMapBlock(x: Int, y: Int, on channel: any LinkChannel) async throws -> Bool {
        // The path comes from the Mac's own manifest, never from the iPhone.
        guard let folder = mapBlocksFolder,
              let block = mapBlocks()?.blocks.first(where: { $0.x == x && $0.y == y }),
              let file = try? FileHandle(forReadingFrom: folder.appending(path: block.file)),
              (try? file.seekToEnd()) == UInt64(block.bytes), (try? file.seek(toOffset: 0)) != nil
        else {
            try await channel.send(.mapBlock(bytes: nil))
            return false
        }
        defer { try? file.close() }
        try await channel.send(.mapBlock(bytes: block.bytes))
        var left = block.bytes
        while left > 0 {
            let count = Int(min(left, Int64(LinkMessage.mapBlockChunkBytes)))
            guard let part = try file.read(upToCount: count), !part.isEmpty else { throw LinkError.connectionLost }
            try await channel.send(part)
            left -= Int64(part.count)
        }
        return true
    }

    /// Sends one block's height grid in parts (IOS-163), or `nil` when there is none.
    private func sendHeights(x: Int, y: Int, on channel: any LinkChannel) async throws {
        // The file is named from the numbers by the Mac itself, never from a name the iPhone sent.
        guard let heights, let listed = heights.list().first(where: { $0.x == x && $0.y == y }),
              let file = try? FileHandle(forReadingFrom: heights.url(x: x, y: y)),
              (try? file.seekToEnd()) == UInt64(listed.bytes), (try? file.seek(toOffset: 0)) != nil
        else {
            try await channel.send(.heights(bytes: nil))
            return
        }
        defer { try? file.close() }
        try await channel.send(.heights(bytes: listed.bytes))
        var left = listed.bytes
        while left > 0 {
            let count = Int(min(left, Int64(LinkMessage.mapBlockChunkBytes)))
            guard let part = try file.read(upToCount: count), !part.isEmpty else { throw LinkError.connectionLost }
            try await channel.send(part)
            left -= Int64(part.count)
        }
    }

    /// The courses here and their deletions; `nil` without a course store.
    private func courseManifest() async throws -> CourseSync.Manifest? {
        guard let courses else { return nil }
        return try await CourseSync.Manifest.of(courses)
    }

    /// The received workouts that have a route here.
    private func routeManifest() async throws -> Set<UUID>? {
        guard let routes else { return nil }
        let received = await inbox.received()
        return try await routes.activityIDsWithRoute().filter { received[$0] != nil }
    }

    /// What was received and is still in the store, described as it is stored here, not as it was sent.
    ///
    /// A copy that changed here since (a second copy of the app writing back an older one lost a title the athlete
    /// gave on the iPhone) then differs from the iPhone's, and is sent again. Before, the digests the iPhone sent were
    /// reported, and the iPhone took the Mac for up to date for good. What a list shows is described for every
    /// workout; everything else for those the iPhone compares in full (``LinkSender/fullComparisonAge``), so that a
    /// session doesn't read years of samples. Older ones keep the digest of what was sent.
    func manifest() async throws -> [UUID: ActivityDigest] {
        let received = await inbox.received()
        guard !received.isEmpty else { return [:] }
        let items = try await store.activityListItems(in: Date.distantPast...Date.distantFuture)
        let cutoff = now().addingTimeInterval(-LinkSender.fullComparisonAge)
        var manifest: [UUID: ActivityDigest] = [:]
        var recent: [UUID] = []
        for item in items {
            guard let sent = received[item.id] else { continue }
            manifest[item.id] = ActivityDigest(summary: ActivityDigest.summary(of: item), content: sent.content)
            if item.start >= cutoff { recent.append(item.id) }
        }
        for start in stride(from: 0, to: recent.count, by: LinkSender.batchSize) {
            let ids = Array(recent[start..<min(start + LinkSender.batchSize, recent.count)])
            for activity in try await store.activities(ids: ids).values {
                manifest[activity.id] = ActivityDigest(activity)
            }
        }
        return manifest
    }
}
