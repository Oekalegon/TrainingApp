import Foundation
import TrainingCore

extension MicroCycleViewModel {
    /// The form graph (IOS-102) of `window`, or of ``FormGraph/window(around:calendar:)`` around `today`.
    ///
    /// Loads the window and the day before it first, whose figures the first day shows; ``metrics(in:asOf:)``
    /// explains what else stays loaded. A later load of a narrower range doesn't change the returned graph.
    ///
    /// - Parameters:
    ///   - window: The days to show; `nil` for the window around `today`.
    ///   - today: Where past turns into future.
    func formGraph(in window: ClosedRange<Date>? = nil, asOf today: Date = .now) async -> FormGraph {
        let calendar = self.calendar
        let window = window ?? FormGraph.window(around: today, calendar: calendar)
        let loaded = await metrics(
            in: FormGraph.firstMetricsDay(for: window, calendar: calendar)...window.upperBound, asOf: today
        )
        return FormGraph.make(metrics: loaded, window: window, asOf: today, calendar: calendar)
    }
}
