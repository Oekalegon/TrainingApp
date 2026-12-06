import Foundation
import TrainingCore

/// The x-axis day domain of a chart of `FitnessMetrics` (MVP1-55) — derived only from `metrics`, never from a
/// highlighted period, so that charts of the same `metrics` agree on the x-axis.
enum ChartDayDomain {
    static func range(for metrics: [FitnessMetrics]) -> ClosedRange<Date> {
        guard let first = metrics.first?.day, let last = metrics.last?.day else {
            let now = Date()
            return now...now
        }
        return first...last
    }
}
