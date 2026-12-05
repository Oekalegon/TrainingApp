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
            circleDays: activityDays(in: window, asOf: today),
            fitnessPeak: fitnessPeak(around: anchor(of: window, asOf: today))
        )
    }

    /// How far the year whose highest fitness sets a graph's vertical range reaches to either side of its anchor.
    private static let halfYear = 183

    /// The day a graph's year lies around: `today` while `window` holds it, so that the weeks around today share one
    /// scale; otherwise the day the window was laid around, ``FormGraph/daysBeforeToday`` after its start.
    private func anchor(of window: ClosedRange<Date>, asOf today: Date) -> Date {
        let todayStart = calendar.startOfDay(for: today)
        if window.contains(todayStart) { return todayStart }
        return calendar.date(byAdding: .day, value: FormGraph.daysBeforeToday, to: window.lowerBound)!
    }

    private func year(around anchor: Date) -> ClosedRange<Date> {
        let calendar = self.calendar
        let day = calendar.startOfDay(for: anchor)
        let first = calendar.date(byAdding: .day, value: -Self.halfYear, to: day)!
        let last = calendar.date(byAdding: .day, value: Self.halfYear, to: day)!
        return first...last
    }

    /// The highest fitness of the year around `anchor`, from ``fitnessHistory`` and the loaded metrics; `nil` without
    /// any. Days further ahead than what is loaded don't count: only settled days are kept in the history.
    private func fitnessPeak(around anchor: Date) -> Double? {
        let year = year(around: anchor)
        // A day's figures are those of the day before.
        return [fitnessHistory, model.metrics]
            .compactMap { metrics in metrics.lazy.filter { year.contains($0.day) }.map(\.ctl).max() }
            .max()
    }

    /// Reads the settled fitness of the years around the cards of the displayed period and its neighbors from the
    /// metrics cache, without loading their activities: the week screen's own load is far shorter than a year. A
    /// failed read keeps what there was.
    func refreshFitnessHistory(asOf today: Date = .now) async {
        guard let cache = model.stores.fitnessMetricsCacheStore else { return }
        let years = cachedPeriods.map { period in
            let shown = period.start...period.lastDay(calendar: calendar)
            return year(around: anchor(of: FormCard.window(showing: shown, asOf: today, calendar: calendar), asOf: today))
        }
        guard let first = years.map(\.lowerBound).min(), let last = years.map(\.upperBound).max() else { return }
        let todayStart = calendar.startOfDay(for: today)
        do {
            let cached = try await cache.cachedMetrics(in: first...last)
            // Today and later are never settled, and rows from the watermark on wait to be computed again.
            let stale = try await cache.dirtyWatermark() ?? .distantFuture
            let settled = cached.filter { $0.day < min(todayStart, stale) }.sorted { $0.day < $1.day }
            // Assigned only when it differs, so that a load that found nothing new redraws nothing. Compared by what
            // counts here: other figures can be NaN, which equals nothing.
            if !settled.elementsEqual(fitnessHistory, by: { $0.day == $1.day && $0.ctl == $1.ctl }) {
                fitnessHistory = settled
            }
        } catch {}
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
