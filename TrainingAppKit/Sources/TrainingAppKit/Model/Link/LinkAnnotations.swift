import Foundation
import TrainingCore

/// What the iPhone knows about the workouts beyond the workouts themselves, which the Mac can't work out (APP-78): the
/// pieces of each joined workout, which never go to the Mac, and the overlap warnings the athlete dismissed.
///
/// Sent whole whenever it differs from what the Mac has; it is small.
struct LinkAnnotations: Codable, Equatable, Sendable {
    /// Joined activity id → its pieces, earliest first.
    var joins: [UUID: [JoinedPart]] = [:]
    /// Ordered, so that the same dismissals always compare equal.
    var dismissedOverlaps: [DismissedOverlap] = []

    var isEmpty: Bool { joins.isEmpty && dismissedOverlaps.isEmpty }

    /// What the iPhone's `store` holds, for the joins among `shown` (a join that isn't shown has no place on the Mac).
    static func read(from store: any ActivityStore, shown: Set<UUID>) async throws -> LinkAnnotations {
        var annotations = LinkAnnotations()
        for (joinID, partIDs) in try await store.joinedActivityComponentIDs() where shown.contains(joinID) {
            let found = try await store.activities(ids: partIDs)
            annotations.joins[joinID] = partIDs.compactMap { found[$0] }.map(JoinedPart.init)
                .sorted { $0.start < $1.start }
        }
        annotations.dismissedOverlaps = try await store.dismissedOverlaps()
            .sorted { ($0.first, $0.second) < ($1.first, $1.second) }
        return annotations
    }
}
