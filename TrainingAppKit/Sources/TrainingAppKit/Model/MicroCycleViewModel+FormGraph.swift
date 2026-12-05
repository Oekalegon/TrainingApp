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
        let window = window ?? FormGraph.window(around: today, calendar: calendar)
        return FormGraph.make(
            metrics: model.metrics, window: window, asOf: today, calendar: calendar,
            circleDays: activityDays(in: window, asOf: today)
        )
    }

    /// The days of `window` with something done, and from `today` on those with a workout or race still to come: the
    /// days the form graph gives a circle. A plan that was missed, or is matched to an activity, adds none of its own.
    private func activityDays(in window: ClosedRange<Date>, asOf today: Date) -> Set<Date> {
        let calendar = self.calendar
        let todayStart = calendar.startOfDay(for: today)
        let dayAfter = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: window.upperBound))!
        let done = model.activities.map(\.start)
        let toCome = (model.plans.filter { $0.completedActivityID == nil }.map(\.date) + model.races.map(\.date))
            .filter { $0 >= todayStart }
        return Set((done + toCome).filter { $0 >= window.lowerBound && $0 < dayAfter }.map { calendar.startOfDay(for: $0) })
    }

    /// Loads the days the graph of `window` is made from (``FormGraph/metricsRange(for:calendar:)``), unless the
    /// model holds them already; ``metrics(in:asOf:)`` explains what else stays loaded.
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
        _ = await metrics(in: FormGraph.metricsRange(for: graph.window, calendar: calendar), asOf: today)
    }
}
