import Foundation
import TrainingCore

/// What the iPhone and the Mac say to each other (MAC-102, MAC-103). The iPhone asks and sends; the Mac
/// answers each message.
enum LinkMessage: Codable, Sendable {
    /// iPhone: opens a session.
    case hello(version: Int)
    /// Mac: what it already has.
    case manifest(version: Int, activities: [UUID: ActivityDigest], profile: AthleteProfile?)
    /// iPhone: completed workouts the Mac should store.
    case activities([LinkedActivity])
    /// iPhone: workouts that are gone from the iPhone.
    case remove([UUID])
    /// iPhone: the athlete's profile.
    case profile(AthleteProfile)
    /// iPhone: nothing more follows.
    case finish
    /// Mac: the last message has been stored.
    case done

    static let version = 1
}

/// A completed workout with the digest the Mac remembers it by.
struct LinkedActivity: Codable, Sendable {
    let activity: Activity
    let digest: ActivityDigest
}
