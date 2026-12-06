import Foundation
import TrainingCore

/// The fitness that the plans and races ahead lead to, further than what the model has loaded: the form graph's
/// vertical range counts half a year ahead (IOS-103), whichever days happen to be loaded. Reads the stores and writes
/// nothing, computing the series as the model does, from the settled days of the fitness cache on.
@MainActor
struct FitnessProjection {
    let model: TrainingModel

    /// How far back the series is computed from the workouts when there is nothing settled to start from.
    static let uncachedDays = 182
    /// The load calculators a day's load is taken from, in order of preference.
    static let calculators: [any LoadCalculator] = [
        ExponentialTRIMPCalculator(), ImportedLoadCalculator(), DurationRPECalculator(),
    ]

    /// - Parameters:
    ///   - settled: The settled days before `today`, in day order. The series goes on from the last of them.
    ///   - end: The last day to compute.
    ///   - today: Where past turns into future.
    /// - Returns: The days after the last of `settled` (without any, from the first with a load) through `end`.
    func metrics(after settled: [FitnessMetrics], through end: Date, asOf today: Date) async throws -> [FitnessMetrics] {
        let stores = model.stores
        let athlete = model.athlete
        let calendar = MicroCycleViewModel.calendar(for: athlete)
        let start = calendar.startOfDay(for: today)
        guard end >= start else { return [] }
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: start)! }
        let computeFrom = settled.last.flatMap { calendar.date(byAdding: .day, value: 1, to: $0.day) }
            ?? day(-Self.uncachedDays)
        let afterEnd = calendar.date(byAdding: .day, value: 1, to: end)!.addingTimeInterval(-1)

        let activities = try await stores.activityStore.activities(in: computeFrom...day(1).addingTimeInterval(-1))
        let plans = try await stores.activePlannedActivities(in: start...afterEnd)
        let races = try await stores.raceStore.races(in: start...afterEnd).map { race -> Race in
            var race = race
            race.date = calendar.startOfDay(for: race.date)
            return race
        }
        let workouts = try await stores.workoutStore.workouts()
        let loads = DailyLoadSeries().days(
            activities: activities, plans: plans, workouts: workouts, races: races,
            estimator: await model.refinedEstimator(),
            calculators: Self.calculators,
            athlete: athlete, today: today
        ).filter { $0.day >= computeFrom && $0.day <= end }
        let loadsByDay = Dictionary(loads.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })

        // After settled days the series goes on without a gap.
        guard var cursor = settled.isEmpty ? loads.map(\.day).min() : computeFrom else { return [] }
        var series: [DayLoad] = []
        while cursor <= end {
            series.append(loadsByDay[cursor] ?? DayLoad(day: cursor, load: 0, isProjected: cursor >= start))
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor)!
        }
        return FitnessMetricsCalculator().metrics(
            for: series, parameters: model.parameters,
            seed: settled.last.map { (ctl: $0.ctl, atl: $0.atl) },
            recentLoads: settled.map(\.load)
        )
    }
}
