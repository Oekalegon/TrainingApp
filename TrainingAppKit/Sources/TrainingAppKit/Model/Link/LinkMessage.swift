import Foundation
import TrainingCore

/// What the iPhone and the Mac say to each other (MAC-102, MAC-103). The iPhone asks and sends; the Mac
/// answers each message.
enum LinkMessage: Codable, Sendable {
    /// iPhone: opens a session.
    case hello(version: Int)
    /// Mac: what it already has. `routes` are the workouts it has a route for (MAC-108); optional so that the
    /// iPhone can still read the version of an older Mac and say the two don't match.
    case manifest(version: Int, activities: [UUID: ActivityDigest], profile: AthleteProfile?, routes: Set<UUID>?)
    /// iPhone: completed workouts the Mac should store.
    case activities([LinkedActivity])
    /// iPhone: workouts that are gone from the iPhone.
    case remove([UUID])
    /// iPhone: routes of workouts the Mac has (MAC-108). Never through iCloud, like the workouts.
    case routes([ActivityRoute])
    /// iPhone: the athlete's profile.
    case profile(AthleteProfile)
    /// iPhone: nothing more follows.
    case finish
    /// Mac: the last message has been stored.
    case done

    /// 2 since routes (MAC-108).
    static let version = 2
}

/// A completed workout with the digest the Mac remembers it by.
struct LinkedActivity: Codable, Sendable {
    let activity: Activity
    let digest: ActivityDigest
}
