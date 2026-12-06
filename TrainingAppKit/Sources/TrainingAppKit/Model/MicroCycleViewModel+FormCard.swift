import Foundation
import TrainingCore

extension MicroCycleViewModel {
    /// The form card (IOS-104) of the period starting `periodStart`, from what the model holds now; ``load(asOf:)``
    /// brings in what it needs for the displayed period and its neighbors.
    ///
    /// - Parameters:
    ///   - periodStart: The first day of the micro-cycle shown.
    ///   - today: Where past turns into future.
    ///   - includesTotals: `false` for the Dashboard (IOS-110), which shows none: they are then left empty, unfigured.
    func formCard(for periodStart: Date, asOf today: Date = .now, includesTotals: Bool = true) -> FormCard {
        let period = period(startingAt: periodStart)
        let shown = period.start...period.lastDay(calendar: calendar)
        let todayStart = calendar.startOfDay(for: today)
        let totals = includesTotals ? formCardTotals(for: period.start, asOf: today) : .none
        return FormCard(
            graph: formGraph(in: FormCard.window(showing: shown, asOf: today, calendar: calendar), asOf: today),
            shownPeriod: shown,
            figuresDay: shown.contains(todayStart) ? todayStart : shown.upperBound,
            totals: includesTotals && !isLoaded(period) ? totals.notLoaded : totals
        )
    }

    /// The totals of the period starting `periodStart`. What is done counts the activities up to today. Cached per
    /// period (``formCardTotalsCaches``): the period swipe draws three cards on every frame.
    func formCardTotals(for periodStart: Date, asOf today: Date = .now) -> FormCardTotals {
        clearFormCardTotalsIfInputsChanged(asOf: today)
        let period = period(startingAt: periodStart)
        if let cached = formCardTotalsCaches[period] { return cached }

        let range = period.start...period.lastDay(calendar: calendar)
        let done = statisticsCalculator.periodStatsSplit(
            activities: model.activities, plans: [], workouts: model.workouts, athlete: model.athlete,
            range: range, asOf: today, paceHistory: paceHistory
        ).actual
        let planned = plannedTotals(in: period)
        let estimated = plannedEstimates(in: period)
        // A load scored from perceived effort rather than heart rate (MVP2-8).
        let isDoneLoadEstimated = model.activities.contains { activity in
            let day = calendar.startOfDay(for: activity.start)
            guard range.contains(day), day <= calendar.startOfDay(for: today) else { return false }
            return scoredLoad(for: activity)?.method.isEstimate ?? false
        }

        let main = model.athlete.mainSport
        let totals = FormCardTotals(
            distance: FormCardTotal(
                kind: .distance, done: done[main]?.distanceMeters ?? 0,
                planned: planned.filter { $0.sport == main }.reduce(0) { $0 + $1.distanceMeters },
                sportName: main.displayName, isPlannedEstimated: estimated.distance
            ),
            time: FormCardTotal(
                kind: .time, done: done.values.reduce(0) { $0 + $1.time },
                planned: planned.reduce(0) { $0 + $1.time }, isPlannedEstimated: estimated.time
            ),
            load: FormCardTotal(
                kind: .load, done: done.values.reduce(0) { $0 + $1.load },
                planned: planned.reduce(0) { $0 + $1.load },
                isDoneEstimated: isDoneLoadEstimated, isPlannedEstimated: estimated.load
            )
        )
        formCardTotalsCaches[period] = totals
        return totals
    }

    /// Which planned totals of `period` include an estimate (MVP2-8), over the plans and races
    /// ``plannedTotals(in:)`` counts: a load the athlete didn't set, a main sport's distance or a duration forecast
    /// from the athlete's paces, and a race's time, which is always one.
    private func plannedEstimates(in period: DisplayPeriod) -> (distance: Bool, time: Bool, load: Bool) {
        let range = period.start...period.lastDay(calendar: calendar)
        let workouts = Dictionary(model.workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let plans = model.plans.filter { range.contains(calendar.startOfDay(for: $0.date)) }
        let planned = plans.compactMap { plan in workouts[plan.workoutID].map { (plan: plan, workout: $0) } }
        let races = model.races.filter { range.contains(calendar.startOfDay(for: $0.date)) }
        let main = model.athlete.mainSport
        return (
            distance: planned.contains { $0.workout.sport == main && $0.workout.isDistanceForecast },
            time: !races.isEmpty || planned.contains { $0.workout.isDurationForecast },
            load: races.contains { $0.expectedLoadOverride == nil } || planned.contains { $0.plan.isExpectedLoadEstimated }
        )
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
