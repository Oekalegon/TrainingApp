import Foundation
import TrainingCore

/// One calendar day's total training load, for `FitnessChartView`'s daily-load dots.
struct DailyLoad: Hashable {
    let day: Date
    let load: Double

    /// One entry per calendar day with an actual training load, loads summed if `metrics` has
    /// more than one entry for the same day — `FitnessMetrics.day` is meant to be unique per day
    /// (`FitnessMetricsCalculator` produces exactly one row per input day), but a duplicate-row
    /// bug upstream (the same class of concurrent-upsert race `MVP1-26` fixed for activities) can
    /// still surface as several separate rows for one day, each carrying a single activity's load
    /// instead of the day's total. Summing here shows the correct daily TRIMP regardless, though
    /// the root cause still belongs in TrainingKit's `FitnessMetricsCacheStore.upsert`. Days with
    /// no load (rest days) are dropped, since a dot at zero carries no information.
    static func aggregating(_ metrics: [FitnessMetrics]) -> [DailyLoad] {
        var totals: [Date: Double] = [:]
        for point in metrics {
            totals[point.day, default: 0] += point.load
        }
        return totals
            .filter { $0.value > 0 }
            .map { DailyLoad(day: $0.key, load: $0.value) }
            .sorted { $0.day < $1.day }
    }
}

/// A week's ``DailyLoad`` split into what was actually performed vs. what's planned — see
/// `MicroCycleViewModel.dailyLoadSplit(for:)`'s own doc comment for why this is two independent figures
/// rather than `FitnessMetrics.load`'s single merged one. Not `public`, matching `DailyLoad`
/// itself: both are `DailyLoadChartView`-internal shapes, not part of `TrainingAppKit`'s public API.
struct DailyLoadSplit: Hashable {
    let actual: [DailyLoad]
    let planned: [DailyLoad]

    /// The split of the days in `range`. Performed loads come from the completed workouts; planned ones
    /// only from `today` on, so a plan that was never performed doesn't linger as a bar. The iPhone's
    /// load charts and the Mac's graph both use this.
    static func make(
        activities: [Activity], plans: [PlannedActivity], workouts: [StructuredWorkout], athlete: AthleteProfile,
        in range: ClosedRange<Date>, calendar: Calendar, calculator: StatisticsCalculator, asOf today: Date
    ) -> DailyLoadSplit {
        let todayStart = calendar.startOfDay(for: today)

        let activitiesByDay = Dictionary(grouping: activities.filter { range.contains(calendar.startOfDay(for: $0.start)) }) {
            calendar.startOfDay(for: $0.start)
        }
        let actual = activitiesByDay.map { day, activities in
            DailyLoad(day: day, load: activities.reduce(0) { $0 + calculator.summary(for: $1, athlete: athlete).load.value })
        }

        let workoutsByID = Dictionary(workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let plansByDay = Dictionary(grouping: plans.filter { plan in
            let day = calendar.startOfDay(for: plan.date)
            return range.contains(day) && day >= todayStart
        }) {
            calendar.startOfDay(for: $0.date)
        }
        let planned = plansByDay.map { day, plans -> DailyLoad in
            let load = plans.reduce(0.0) { total, plan in
                guard let workout = workoutsByID[plan.workoutID] else { return total }
                let estimate = plan.expectedLoadOverride
                    ?? calculator.estimator.estimatedLoad(for: workout, athlete: athlete).value
                return total + estimate
            }
            return DailyLoad(day: day, load: load)
        }

        return DailyLoadSplit(
            actual: actual.filter { $0.load > 0 }.sorted { $0.day < $1.day },
            planned: planned.filter { $0.load > 0 }.sorted { $0.day < $1.day }
        )
    }
}
