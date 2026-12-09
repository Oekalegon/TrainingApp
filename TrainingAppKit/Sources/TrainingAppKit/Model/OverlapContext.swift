import Foundation
import TrainingCore

/// A specific overlap pairing for one activity, surfaced on the activity's detail screen (MVP1-63) —
/// see ``MicroCycleViewModel/overlapContext(for:)``.
public struct OverlapContext: Hashable {
    /// What to do about this pair — see ``OverlapRecommendation``.
    public let recommendation: OverlapRecommendation
    /// The other activity in the pair (not the one whose detail screen this is showing).
    public let otherActivity: Activity
    /// ``otherActivity``'s title (MVP2-152), as ``MicroCycleViewModel/activityTitle(for:)`` gives it.
    public let otherActivityTitle: String
}
