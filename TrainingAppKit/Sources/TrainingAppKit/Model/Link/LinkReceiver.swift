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
        var changedSomething: Bool { received > 0 || removed > 0 || profileChanged }
    }

    let inbox: LinkInbox
    let store: any ActivityStore

    /// Serves the session on `channel` until the iPhone finishes.
    ///
    /// - Parameter progress: Called after each stored message with the session's changes so far.
    /// - Throws: When the connection or the storing fails; what was stored before stays.
    func serve(_ channel: any LinkChannel, progress: @Sendable (Summary) async -> Void = { _ in }) async throws {
        guard case .hello(let version) = try await channel.receiveMessage() else { throw LinkError.unexpectedMessage }
        try await channel.send(.manifest(
            version: LinkMessage.version, activities: try await manifest(), profile: await inbox.profile()
        ))
        guard version == LinkMessage.version else { throw LinkError.versionMismatch }
        var summary = Summary()
        while true {
            switch try await channel.receiveMessage() {
            case .activities(let linked):
                try await store.upsert(linked.map(\.activity))
                try await inbox.record(linked)
                summary.received += linked.count
            case .remove(let ids):
                for id in ids { try await store.deleteActivity(id: id) }
                try await inbox.forget(ids)
                summary.removed += ids.count
            case .profile(let profile):
                try await inbox.save(profile)
                summary.profileChanged = true
            case .finish:
                try await channel.send(.done)
                return
            case .hello, .manifest, .done:
                throw LinkError.unexpectedMessage
            }
            await progress(summary)
            try await channel.send(.done)
        }
    }

    /// What was received and is still in the store.
    private func manifest() async throws -> [UUID: ActivityDigest] {
        let received = await inbox.received()
        guard !received.isEmpty else { return [:] }
        let stored = Set(try await store.activityListItems(in: Date.distantPast...Date.distantFuture).map(\.id))
        return received.filter { stored.contains($0.key) }
    }
}
