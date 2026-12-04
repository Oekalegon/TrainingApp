import Foundation
import TrainingCore

/// How much a week's training varies, from its monotony (the mean of the daily load over its standard
/// deviation, over seven days): the zones of the Mac's monotony graph (MAC-101).
enum MonotonyZone: CaseIterable {
    case varied, even, monotonous

    /// Where a week starts to count as even. The app's own mark, after the usual advice; TrainingKit only
    /// has the upper limit.
    static let evenFrom = 1.5
    /// Where TrainingKit's plan checks call a week monotonous (``PlanGuardrails/maxMonotony``).
    static let monotonousFrom = PlanGuardrails().maxMonotony

    init(monotony: Double) {
        self = monotony > Self.monotonousFrom ? .monotonous : monotony > Self.evenFrom ? .even : .varied
    }

    var label: String {
        switch self {
        case .varied: "Varied"
        case .even: "Even"
        case .monotonous: "Monotonous"
        }
    }

    /// The zone's band on an axis that ends at `top`.
    func range(upTo top: Double) -> ClosedRange<Double> {
        switch self {
        case .varied: 0...Self.evenFrom
        case .even: Self.evenFrom...Self.monotonousFrom
        case .monotonous: Self.monotonousFrom...max(top, Self.monotonousFrom)
        }
    }
}
