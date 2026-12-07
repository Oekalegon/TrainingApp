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
        /// Workouts whose route the Mac lacks, newest first (MAC-108).
        var routeIDs: [UUID] = []
        var isEmpty: Bool { activityIDs.isEmpty && removedIDs.isEmpty && !sendsProfile && routeIDs.isEmpty }
        /// Whether only routes are to be sent: of workouts the athlete already sent, so not asked about.
        var isOnlyRoutes: Bool { activityIDs.isEmpty && removedIDs.isEmpty && !sendsProfile && !routeIDs.isEmpty }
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

    /// Asks the Mac what it has and ends the session.
    func check(_ channel: any LinkChannel) async throws -> Pending {
        let pending = try await open(channel).pending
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
        let (pending, profile) = try await open(channel)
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

    private func open(_ channel: any LinkChannel) async throws -> (pending: Pending, profile: AthleteProfile?) {
        try await channel.send(.hello(version: LinkMessage.version))
        guard case .manifest(let version, let onMac, let macProfile, let macRoutes) = try await channel.receiveMessage() else {
            throw LinkError.unexpectedMessage
        }
        guard version == LinkMessage.version else { throw LinkError.versionMismatch }
        let profile = try await profile()
        var pending = try await pending(onMac: onMac, routesOnMac: macRoutes ?? [])
        pending.sendsProfile = profile != nil && profile != macProfile
        return (pending, profile)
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
