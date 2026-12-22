import Foundation
import TrainingCore

/// One piece a joined activity was made from, as its card shows it (IOS-121). The Mac has no pieces of its own, so the
/// iPhone sends these (APP-78).
struct JoinedPart: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let start: Date
    let duration: TimeInterval

    init(id: UUID, start: Date, duration: TimeInterval) {
        self.id = id
        self.start = start
        self.duration = duration
    }

    init(_ activity: Activity) {
        self.init(id: activity.id, start: activity.start, duration: activity.duration)
    }
}
