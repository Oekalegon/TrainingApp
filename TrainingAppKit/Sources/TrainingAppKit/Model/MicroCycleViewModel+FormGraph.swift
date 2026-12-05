import Foundation
import TrainingCore

extension MicroCycleViewModel {
    /// The form graph (IOS-102) of `window`, or of ``FormGraph/window(around:calendar:)`` around `today`, from the
    /// metrics the model holds now. Loads nothing, so a view that reads it follows every change to them.
    ///
    /// The model holds one range of days, which moving to another period replaces. ``load(asOf:)`` includes the
    /// windows of the displayed period's form card and its neighbors' (``screenRange(asOf:)``). When
    /// ``FormGraph/coversWindow`` is `false` for another window, ``loadFormGraph(in:asOf:)`` brings it in.
    ///
    /// - Parameters:
    ///   - window: The days to show; `nil` for the window around `today`.
    ///   - today: Where past turns into future.
    func formGraph(in window: ClosedRange<Date>? = nil, asOf today: Date = .now) -> FormGraph {
        let calendar = self.calendar
        return FormGraph.make(
            metrics: model.metrics, window: window ?? FormGraph.window(around: today, calendar: calendar),
            asOf: today, calendar: calendar
        )
    }

    /// Loads `window` and the day before it, whose figures the first day shows, unless the model holds them
    /// already; ``metrics(in:asOf:)`` explains what else stays loaded.
    ///
    /// A load that fails, or one for a narrower range that finishes later, leaves ``FormGraph/coversWindow``
    /// `false`.
    ///
    /// - Parameters:
    ///   - window: The days to load; `nil` for the window around `today`.
    ///   - today: Passed through to the load.
    func loadFormGraph(in window: ClosedRange<Date>? = nil, asOf today: Date = .now) async {
        let graph = formGraph(in: window, asOf: today)
        guard !graph.coversWindow else { return }
        let first = FormGraph.firstMetricsDay(for: graph.window, calendar: calendar)
        _ = await metrics(in: first...graph.window.upperBound, asOf: today)
    }
}
