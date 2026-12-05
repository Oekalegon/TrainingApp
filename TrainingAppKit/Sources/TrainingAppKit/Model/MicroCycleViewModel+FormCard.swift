import Foundation
import TrainingCore

extension MicroCycleViewModel {
    /// The form card (IOS-104) of the period starting `periodStart`, from what the model holds now; ``load(asOf:)``
    /// brings in what it needs for the displayed period and its neighbors.
    ///
    /// - Parameters:
    ///   - periodStart: The first day of the micro-cycle shown.
    ///   - today: Where past turns into future.
    func formCard(for periodStart: Date, asOf today: Date = .now) -> FormCard {
        let period = period(startingAt: periodStart)
        let shown = period.start...period.lastDay(calendar: calendar)
        let todayStart = calendar.startOfDay(for: today)
        return FormCard(
            graph: formGraph(in: FormCard.window(showing: shown, asOf: today, calendar: calendar), asOf: today),
            shownPeriod: shown,
            figuresDay: shown.contains(todayStart) ? todayStart : shown.upperBound,
            totals: formCardTotals(for: period.start, asOf: today)
        )
    }

    /// The totals of the period starting `periodStart`. What is done comes from ``sportStatsPages(for:asOf:)``,
    /// so that the card and the statistics bar agree on it. Cached per period like those pages, and cleared with
    /// them: the week swipe draws three cards on every frame.
    func formCardTotals(for periodStart: Date, asOf today: Date = .now) -> FormCardTotals {
        // First, since it is what notices changed inputs and clears both caches.
        let pages = sportStatsPages(for: periodStart, asOf: today)
        let period = period(startingAt: periodStart)
        if let cached = formCardTotalsCaches[period] { return cached }

        // Everything planned, counted as of the first day with nothing done: TrainingKit's own "planned" leaves out
        // what is past or matched to an activity.
        let plans = model.plans.map { plan in
            var open = plan
            open.completedActivityID = nil
            return open
        }
        let planned = statisticsCalculator.periodStatsSplit(
            activities: [], plans: plans, workouts: model.workouts, races: model.races, athlete: model.athlete,
            range: period.start...period.lastDay(calendar: calendar), asOf: period.start, paceHistory: paceHistory
        ).planned

        let main = model.athlete.mainSport
        let totals = FormCardTotals(
            distance: FormCardTotal(
                kind: .distance, done: pages.first { $0.sport == main }?.distanceMeters ?? 0,
                planned: planned[main]?.distanceMeters ?? 0
            ),
            time: FormCardTotal(
                kind: .time, done: pages.reduce(0) { $0 + $1.time }, planned: planned.values.reduce(0) { $0 + $1.time }
            ),
            // Every page carries the whole period's load.
            load: FormCardTotal(
                kind: .load, done: pages.first?.load ?? 0, planned: planned.values.reduce(0) { $0 + $1.load }
            )
        )
        formCardTotalsCaches[period] = totals
        return totals
    }

    /// What the week screen loads: the displayed period's load range, widened so that the form cards of it and its
    /// neighbors have their whole graph, and don't fill in after a swipe.
    func screenRange(asOf today: Date) -> ClosedRange<Date> {
        cachedPeriods.reduce(loadRange(for: displayedPeriodStart)) { range, period in
            let window = FormCard.window(
                showing: period.start...period.lastDay(calendar: calendar), asOf: today, calendar: calendar
            )
            let needed = FormGraph.metricsRange(for: window, calendar: calendar)
            return min(range.lowerBound, needed.lowerBound)...max(range.upperBound, needed.upperBound)
        }
    }
}
