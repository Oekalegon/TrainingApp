import Foundation

/// How an estimated value is told apart (MVP2-8): a planned workout's TRIMP, a distance forecast from
/// the athlete's paces, a load scored from perceived effort, a projected day's fitness figures. On
/// screen such a value is written like any other; VoiceOver says "estimated" before it, and detail
/// views caption it.
enum EstimateMarker {
    /// `value` with "estimated " in front when `isEstimated`, for VoiceOver.
    static func spoken(_ value: String, isEstimated: Bool) -> String {
        isEstimated ? "estimated " + value : value
    }
}
