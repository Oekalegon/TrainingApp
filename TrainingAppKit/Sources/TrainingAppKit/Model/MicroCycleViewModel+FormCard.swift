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
        // The model holds metrics for every day it has loaded, so a missing one means the week isn't in it.
        let loadedDays = model.metrics.lazy.filter { shown.contains($0.day) }.count
        let isPeriodLoaded = loadedDays >= period.lengthInDays
        let totals = formCardTotals(for: period.start, asOf: today)
        return FormCard(
            graph: formGraph(in: FormCard.window(showing: shown, asOf: today, calendar: calendar), asOf: today),
            shownPeriod: shown,
            figuresDay: shown.contains(todayStart) ? todayStart : shown.upperBound,
            totals: isPeriodLoaded ? totals : totals.notLoaded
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

        let planned = plannedTotals(in: period)

        let main = model.athlete.mainSport
        let totals = FormCardTotals(
            distance: FormCardTotal(
                kind: .distance, done: pages.first { $0.sport == main }?.distanceMeters ?? 0,
                planned: planned.filter { $0.sport == main }.reduce(0) { $0 + $1.distanceMeters },
                sportName: main.displayName
            ),
            time: FormCardTotal(
                kind: .time, done: pages.reduce(0) { $0 + $1.time }, planned: planned.reduce(0) { $0 + $1.time }
            ),
            // Every page carries the whole period's load.
            load: FormCardTotal(
                kind: .load, done: pages.first?.load ?? 0, planned: planned.reduce(0) { $0 + $1.load }
            )
        )
        formCardTotalsCaches[period] = totals
        return totals
    }

    /// Everything planned in `period`, as shares by sport. A completed plan counts what its activity's card says
    /// it expected (``linkedPlanExpectation(for:)``), which isn't informed by how it was then done; when that
    /// activity isn't loaded, it is estimated as before its day (``plannedLoadCalculator(before:)``). The others,
    /// also the missed ones, and the races are estimated as plans still open.
    private func plannedTotals(in period: DisplayPeriod) -> [(sport: Sport, distanceMeters: Double, time: TimeInterval, load: Double)] {
        let range = period.start...period.lastDay(calendar: calendar)
        let activities = Dictionary(model.activities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var totals: [(sport: Sport, distanceMeters: Double, time: TimeInterval, load: Double)] = []
        // TrainingKit's own "planned" leaves out what is past or matched to an activity: the plans are handed to it
        // as open ones, counted as of the first day.
        func add(_ plans: [PlannedActivity], races: [Race], calculator: StatisticsCalculator) {
            let split = calculator.periodStatsSplit(
                activities: [], plans: plans, workouts: model.workouts, races: races, athlete: model.athlete,
                range: range, asOf: period.start, paceHistory: paceHistory
            ).planned
            totals += split.map { ($0.key, $0.value.distanceMeters, $0.value.time, $0.value.load) }
        }
        var others: [PlannedActivity] = []
        for plan in model.plans where range.contains(calendar.startOfDay(for: plan.date)) {
            var open = plan
            open.completedActivityID = nil
            guard let activityID = plan.completedActivityID else {
                others.append(open)
                continue
            }
            if let activity = activities[activityID], activity.linkedPlanID == plan.id,
               let workout = model.workouts.first(where: { $0.id == plan.workoutID }),
               let expected = linkedPlanExpectation(for: activity) {
                totals.append((workout.sport, expected.distanceMeters ?? 0, expected.duration ?? 0, expected.load ?? 0))
            } else {
                add([open], races: [], calculator: plannedLoadCalculator(before: calendar.startOfDay(for: plan.date)))
            }
        }
        add(others, races: model.races, calculator: statisticsCalculator)
        return totals
    }

    /// Loads again when a new day has begun: the graphs' windows move with today, and can then reach past what
    /// was loaded for the week.
    func dayChanged(asOf today: Date = .now) async {
        await load(asOf: today)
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
