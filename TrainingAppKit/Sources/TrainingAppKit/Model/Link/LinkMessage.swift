import FeatureStore
import Foundation
import TrainingCore

/// What the iPhone and the Mac say to each other (MAC-102, MAC-103). The iPhone asks and sends; the Mac
/// answers each message.
enum LinkMessage: Codable, Sendable {
    /// iPhone: opens a session.
    case hello(version: Int)
    /// Mac: what it already has. `routes` are the workouts it has a route for (MAC-108), `courses` its courses and their
    /// deletions (MAC-108, version 5); optional so that the iPhone can still read the version of an older Mac and say the
    /// two don't match.
    case manifest(
        version: Int, activities: [UUID: ActivityDigest], profile: AthleteProfile?, routes: Set<UUID>?,
        courses: CourseSync.Manifest?, annotations: LinkAnnotations?)
    /// iPhone: the joined workouts' pieces and the dismissed overlap warnings (APP-78), all of them.
    case annotations(LinkAnnotations)
    /// iPhone: completed workouts the Mac should store.
    case activities([LinkedActivity])
    /// iPhone: workouts that are gone from the iPhone.
    case remove([UUID])
    /// iPhone: routes of workouts the Mac has (MAC-108). Never through iCloud, like the workouts.
    case routes([ActivityRoute])
    /// iPhone: courses newer here than on the Mac, or not on it (MAC-108). Never through iCloud.
    case courses([Course])
    /// iPhone: courses deleted here later than the Mac last changed them.
    case deleteCourses([CourseDeletion])
    /// iPhone: send these courses, newer on the Mac or not here.
    case sendCourses([UUID])
    /// Mac: the courses asked for that it has.
    case courseList([Course])
    /// iPhone: build these map blocks before the others (MVP4-107).
    case wantMapBlocks([MapBlockPlace])
    /// iPhone: the athlete's profile.
    case profile(AthleteProfile)
    /// iPhone: which map blocks has the Mac built (MVP4-106)?
    case listMapBlocks
    /// Mac: its block set, without coarse levels and sources; `nil` when it has built none.
    case mapBlocks(StoreManifest?)
    /// iPhone: send the file of the block at this column and row.
    case sendMapBlock(x: Int, y: Int)
    /// Mac: the block's file follows as raw messages of at most ``mapBlockChunkBytes``, `bytes` in all;
    /// `nil` when the Mac no longer has the block, and then nothing follows.
    case mapBlock(bytes: Int64?)
    /// iPhone: which height grids has the Mac made (IOS-163, version 6)?
    case listHeights
    /// Mac: its height grids, one per block.
    case heightList([HeightFile])
    /// iPhone: send the height grid of the block at this column and row.
    case sendHeights(x: Int, y: Int)
    /// Mac: the grid's file follows as raw messages, as a block's does, `bytes` in all; `nil` when the Mac has no grid
    /// there, and then nothing follows.
    case heights(bytes: Int64?)
    /// iPhone: nothing more follows.
    case finish
    /// Mac: the last message has been stored.
    case done

    /// 2 since routes (MAC-108), 3 since map blocks (MVP4-106), 4 since asking for blocks (MVP4-107), 5 since courses
    /// (MAC-108), 6 since heights (IOS-163), 7 since annotations (APP-78).
    static let version = 7
    /// A block can be larger than one message may be, so its file goes in parts.
    static let mapBlockChunkBytes = 4 * 1024 * 1024
}

/// A completed workout with the digest the Mac remembers it by.
struct LinkedActivity: Codable, Sendable {
    let activity: Activity
    let digest: ActivityDigest
}
