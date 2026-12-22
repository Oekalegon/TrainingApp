import FeatureStore
import Foundation
import TrainingCore

/// The iPhone's end of a session (MAC-103): finds out what the Mac lacks and sends it.
///
/// The Mac mirrors the workouts the iPhone shows, so a deleted or joined workout leaves the Mac too.
struct LinkSender: Sendable {
    /// What the Mac lacks.
    struct Pending: Equatable, Sendable {
        /// New or changed workouts, newest first.
        var activityIDs: [UUID] = []
        /// Workouts the Mac has and the iPhone no longer shows.
        var removedIDs: [UUID] = []
        var sendsProfile = false
        /// Whether the Mac's joins and dismissed warnings are out of date (APP-78).
        var sendsAnnotations = false
        /// Every workout the iPhone shows, whose joins the annotations are about.
        var shownIDs: Set<UUID> = []
        /// Workouts whose route the Mac lacks, newest first (MAC-108).
        var routeIDs: [UUID] = []
        /// The map blocks the Mac has built (MVP4-106), as ``check(_:)`` found them. Not something to upload, so it
        /// doesn't count in ``isEmpty``.
        var mapBlocks: StoreManifest?
        /// Courses added, changed or deleted here by the comparison with the Mac (MAC-108), which runs with each check
        /// and upload without asking. Not something to upload, so it doesn't count in ``isEmpty``.
        var coursesChangedHere = 0
        /// The height grids the Mac has made (IOS-163), as ``check(_:)`` found them. Not something to upload.
        var heights: [HeightFile] = []
        var isEmpty: Bool { activityIDs.isEmpty && removedIDs.isEmpty && !sendsProfile && !sendsAnnotations && routeIDs.isEmpty }
        /// Whether only routes or annotations are to be sent: about workouts the athlete already sent, so not asked about.
        var isOnlyExtras: Bool {
            activityIDs.isEmpty && removedIDs.isEmpty && !sendsProfile && (!routeIDs.isEmpty || sendsAnnotations)
        }
    }

    /// Workouts from this long ago on are compared in full; older ones only by what a list shows, so
    /// that opening the app doesn't read years of samples.
    static let fullComparisonAge: TimeInterval = 90 * 86_400
    /// Workouts per message: small enough to lose little when the connection breaks.
    static let batchSize = 10
    /// Routes per message: a route of an hour has some 3,600 points.
    static let routeBatchSize = 4

    let store: any ActivityStore
    /// The saved athlete profile; `nil` until there is one.
    let profile: @Sendable () async throws -> AthleteProfile?
    var asOf = Date.now
    /// Where the routes are (MAC-108); `nil` sends none.
    var routes: (any RouteStore)? = nil
    /// The map blocks the iPhone has missed (MVP4-107); `nil` asks for none.
    var wanted: WantedMapBlocks? = nil
    /// Where the courses are (MAC-108); `nil` compares none.
    var courses: (any CourseStore)? = nil

    /// Asks the Mac what it has, tells it which map blocks were missed, and ends the session.
    func check(_ channel: any LinkChannel) async throws -> Pending {
        let opened = try await open(channel)
        var pending = opened.pending
        pending.coursesChangedHere = try await syncCourses(with: opened.macCourses, on: channel)
        // The maps of the courses, those from the Mac included, are wanted before the athlete gets there (IOS-160).
        if let wanted, let courses {
            try await wanted.note(courses: try await courses.courseSummaries()) { try await courses.course(id: $0) }
        }
        if let places = await wanted?.blocks(), !places.isEmpty {
            try await send(.wantMapBlocks(places), on: channel)
        }
        try await channel.send(.listMapBlocks)
        guard case .mapBlocks(let blocks) = try await channel.receiveMessage() else { throw LinkError.unexpectedMessage }
        pending.mapBlocks = blocks
        try await channel.send(.listHeights)
        guard case .heightList(let heights) = try await channel.receiveMessage() else { throw LinkError.unexpectedMessage }
        pending.heights = heights
        try await finish(channel)
        return pending
    }

    /// Sends the Mac everything it lacks.
    ///
    /// - Parameter progress: Called with the workouts sent and the number to send.
    /// - Returns: What was sent.
    @discardableResult
    func upload(
        _ channel: any LinkChannel, progress: @Sendable (Int, Int) async -> Void = { _, _ in }
    ) async throws -> Pending {
        let opened = try await open(channel)
        var pending = opened.pending
        let profile = opened.profile
        // Courses changed since the check that led here, or on the Mac meanwhile.
        pending.coursesChangedHere = try await syncCourses(with: opened.macCourses, on: channel)
        // Removals first: a removed workout may share its source with one that is sent.
        if !pending.removedIDs.isEmpty {
            try await send(.remove(pending.removedIDs), on: channel)
        }
        // The profile before the workouts: their load needs its zones.
        if pending.sendsProfile, let profile {
            try await send(.profile(profile), on: channel)
        }
        let total = pending.activityIDs.count
        var sent = 0
        await progress(sent, total)
        for start in stride(from: 0, to: total, by: Self.batchSize) {
            try Task.checkCancellation()
            let ids = Array(pending.activityIDs[start..<min(start + Self.batchSize, total)])
            let found = try await store.activities(ids: ids)
            let linked = ids.compactMap { found[$0] }.map { LinkedActivity(activity: $0, digest: ActivityDigest($0)) }
            if !linked.isEmpty {
                try await send(.activities(linked), on: channel)
            }
            sent += ids.count
            await progress(sent, total)
        }
        if pending.sendsAnnotations, let annotations = opened.annotations {
            try await send(.annotations(annotations), on: channel)
        }
        // After the workouts, which the routes belong to. Not counted in `progress`, which is of workouts.
        if let routes {
            for start in stride(from: 0, to: pending.routeIDs.count, by: Self.routeBatchSize) {
                try Task.checkCancellation()
                var batch: [ActivityRoute] = []
                for id in pending.routeIDs[start..<min(start + Self.routeBatchSize, pending.routeIDs.count)] {
                    if let route = try await routes.route(activityID: id) { batch.append(route) }
                }
                if !batch.isEmpty { try await send(.routes(batch), on: channel) }
            }
        }
        try await finish(channel)
        return pending
    }

    /// Fetches map blocks from the Mac and puts them with the iPhone's maps (MVP4-106). Each block is stored as soon
    /// as it is whole, so a connection that breaks keeps the ones before it.
    ///
    /// - Parameters:
    ///   - blocks: The blocks wanted, of `set`.
    ///   - set: The Mac's block set.
    ///   - progress: Called with the bytes received so far.
    ///   - added: Called after each stored block with its size.
    ///   - heights: The height grids wanted (IOS-163), fetched after the blocks into `heightFiles`.
    func fetch(
        _ blocks: [StoreManifest.Block], of set: StoreManifest, into maps: MacMapBlocks, on channel: any LinkChannel,
        heights: [HeightFile] = [], into heightFiles: HeightFiles? = nil,
        progress: @Sendable (Int64) async -> Void = { _ in }, added: @Sendable (Int64) async -> Void = { _ in }
    ) async throws {
        try await channel.send(.hello(version: LinkMessage.version))
        guard case .manifest(let version, _, _, _, _, _) = try await channel.receiveMessage() else {
            throw LinkError.unexpectedMessage
        }
        guard version == LinkMessage.version else { throw LinkError.versionMismatch }
        var received: Int64 = 0
        // The missed ones first, so that a connection that breaks has most likely brought them.
        let places = Set(await wanted?.blocks() ?? [])
        let missed = blocks.filter { places.contains(MapBlockPlace(x: $0.x, y: $0.y)) }
        for block in missed + blocks.filter({ !places.contains(MapBlockPlace(x: $0.x, y: $0.y)) }) {
            try Task.checkCancellation()
            try await channel.send(.sendMapBlock(x: block.x, y: block.y))
            guard case .mapBlock(let bytes) = try await channel.receiveMessage() else { throw LinkError.unexpectedMessage }
            // Gone, or rebuilt since the list was made: the next check lists it again.
            guard let bytes else { continue }
            let incoming = try maps.incomingFile()
            // Gone once the block is in place; this removes what is left of one that didn't arrive whole.
            defer { try? FileManager.default.removeItem(at: incoming) }
            do {
                let file = try FileHandle(forWritingTo: incoming)
                defer { try? file.close() }
                var left = bytes
                while left > 0 {
                    let part = try await channel.receive()
                    guard !part.isEmpty, Int64(part.count) <= left else { throw LinkError.unexpectedMessage }
                    try file.write(contentsOf: part)
                    left -= Int64(part.count)
                    received += Int64(part.count)
                    await progress(received)
                }
            }
            if bytes == block.bytes {
                try maps.add(block, from: incoming, of: set)
                await added(bytes)
            }
        }
        if let heightFiles {
            for file in heights {
                try Task.checkCancellation()
                try await channel.send(.sendHeights(x: file.x, y: file.y))
                guard case .heights(let bytes) = try await channel.receiveMessage() else { throw LinkError.unexpectedMessage }
                guard let bytes else { continue }
                let incoming = try heightFiles.incomingFile()
                defer { try? FileManager.default.removeItem(at: incoming) }
                try await receive(bytes, into: incoming, on: channel) { part in
                    received += part
                    await progress(received)
                }
                // Made again since the list: the next check lists it again.
                if bytes == file.bytes { try heightFiles.add(file, from: incoming) }
            }
        }
        try await finish(channel)
    }

    /// Writes the `bytes` that follow on `channel` into `file`.
    private func receive(
        _ bytes: Int64, into url: URL, on channel: any LinkChannel, received: (Int64) async -> Void
    ) async throws {
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        var left = bytes
        while left > 0 {
            let part = try await channel.receive()
            guard !part.isEmpty, Int64(part.count) <= left else { throw LinkError.unexpectedMessage }
            try file.write(contentsOf: part)
            left -= Int64(part.count)
            await received(Int64(part.count))
        }
    }

    private func open(
        _ channel: any LinkChannel
    ) async throws -> (
        pending: Pending, profile: AthleteProfile?, macCourses: CourseSync.Manifest?, annotations: LinkAnnotations?
    ) {
        try await channel.send(.hello(version: LinkMessage.version))
        guard case .manifest(let version, let onMac, let macProfile, let macRoutes, let macCourses, let macAnnotations) =
            try await channel.receiveMessage()
        else {
            throw LinkError.unexpectedMessage
        }
        guard version == LinkMessage.version else { throw LinkError.versionMismatch }
        let profile = try await profile()
        var pending = try await pending(onMac: onMac, routesOnMac: macRoutes ?? [])
        pending.sendsProfile = profile != nil && profile != macProfile
        let annotations = try await LinkAnnotations.read(from: store, shown: pending.shownIDs)
        pending.sendsAnnotations = annotations != (macAnnotations ?? LinkAnnotations())
        return (pending, profile, macCourses, annotations)
    }

    /// Brings the courses here and on the Mac together (MAC-108): sends what is newer here, fetches what is newer
    /// there, and passes deletions on both ways; see ``CourseSync/plan(here:there:)``. A course keeps the time of its
    /// last change, so the comparison next time finds the two alike.
    ///
    /// - Returns: How many courses were added, changed or deleted here.
    func syncCourses(with onMac: CourseSync.Manifest?, on channel: any LinkChannel) async throws -> Int {
        guard let courses, let onMac else { return 0 }
        let plan = CourseSync.plan(here: try await CourseSync.Manifest.of(courses), there: onMac)
        if !plan.deleteThere.isEmpty {
            try await send(.deleteCourses(plan.deleteThere), on: channel)
        }
        for start in stride(from: 0, to: plan.send.count, by: CourseSync.batchSize) {
            try Task.checkCancellation()
            var batch: [Course] = []
            for id in plan.send[start..<min(start + CourseSync.batchSize, plan.send.count)] {
                if let course = try await courses.course(id: id) { batch.append(course) }
            }
            if !batch.isEmpty { try await send(.courses(batch), on: channel) }
        }
        var changed = 0
        for deletion in plan.deleteHere {
            try await courses.deleteCourse(id: deletion.id, at: deletion.deletedAt)
            changed += 1
        }
        for start in stride(from: 0, to: plan.fetch.count, by: CourseSync.batchSize) {
            try Task.checkCancellation()
            try await channel.send(.sendCourses(Array(plan.fetch[start..<min(start + CourseSync.batchSize, plan.fetch.count)])))
            guard case .courseList(let received) = try await channel.receiveMessage() else { throw LinkError.unexpectedMessage }
            for course in received {
                try await courses.saveCourse(course)
                changed += 1
            }
        }
        return changed
    }

    func pending(onMac: [UUID: ActivityDigest], routesOnMac: Set<UUID> = []) async throws -> Pending {
        let items = try await store.activityListItems(in: Date.distantPast...Date.distantFuture)
            .sorted { $0.start > $1.start }
        var changed = Set<UUID>()
        var compared: [UUID] = []
        for item in items {
            guard let known = onMac[item.id], known.summary == ActivityDigest.summary(of: item) else {
                changed.insert(item.id)
                continue
            }
            if item.start >= asOf.addingTimeInterval(-Self.fullComparisonAge) { compared.append(item.id) }
        }
        for start in stride(from: 0, to: compared.count, by: Self.batchSize) {
            let ids = Array(compared[start..<min(start + Self.batchSize, compared.count)])
            for activity in try await store.activities(ids: ids).values
            where onMac[activity.id]?.content != ActivityDigest(activity).content {
                changed.insert(activity.id)
            }
        }
        let here = Set(items.map(\.id))
        let withRoute = try await routes?.activityIDsWithRoute() ?? []
        return Pending(
            activityIDs: items.map(\.id).filter(changed.contains),
            // An iPhone without any workout (just set up, nothing imported yet) removes nothing.
            removedIDs: items.isEmpty ? [] : onMac.keys.filter { !here.contains($0) }.sorted { $0.uuidString < $1.uuidString },
            shownIDs: here,
            routeIDs: items.map(\.id).filter { withRoute.contains($0) && !routesOnMac.contains($0) }
        )
    }

    private func send(_ message: LinkMessage, on channel: any LinkChannel) async throws {
        try await channel.send(message)
        guard case .done = try await channel.receiveMessage() else { throw LinkError.unexpectedMessage }
    }

    private func finish(_ channel: any LinkChannel) async throws {
        try await send(.finish, on: channel)
    }
}
