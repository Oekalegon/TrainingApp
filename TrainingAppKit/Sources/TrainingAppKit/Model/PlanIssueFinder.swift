import Foundation
import TrainingCore

/// Runs ``PlanEvaluator`` over everything planned from today on (MAC-109), whatever month the calendar
/// shows. Reads the stores and writes nothing.
@MainActor
struct PlanIssueFinder {
    let model: TrainingModel

    /// How far back the fitness series is taken from the cache, for the rules that compare with the past.
    private static let cachedDays = 90
    /// How far back the series is computed from the workouts when there is nothing cached to start from.
    private static let uncachedDays = 182
    /// A race this soon after the last planned workout is still part of what is planned.
    private static let raceTail = 7

    /// What a check found.
    struct Check: Equatable, Sendable {
        var issues: [PlanIssue] = []
        /// Plans done lately whose workout this device lacks: their load is missing from what is checked.
        var notUploadedCount = 0
    }

    /// - Returns: The issues from `today` to the last planned workout; none when nothing is planned ahead.
    func check(asOf today: Date) async throws -> Check {
        let stores = model.stores
        let athlete = model.athlete
        let calendar = MicroCycleViewModel.calendar(for: athlete)
        let start = calendar.startOfDay(for: today)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: start) ?? start }

        let plans = try await stores.activePlannedActivities(in: start...Date.distantFuture)
        let pending = plans.filter { $0.completedActivityID == nil }
        guard let lastPlanned = pending.map(\.date).max() else { return Check() }

        let allRaces = try await stores.raceStore.races(in: start...Date.distantFuture).map { race -> Race in
            var race = race
            race.date = calendar.startOfDay(for: race.date)
            return race
        }
        var end = calendar.startOfDay(for: lastPlanned)
        let tail = calendar.date(byAdding: .day, value: Self.raceTail, to: end) ?? end
        end = allRaces.map(\.date).filter { $0 > end && $0 <= tail }.max() ?? end
        let races = allRaces.filter { $0.date <= end }

        let past = try await cachedMetrics(from: day(-Self.cachedDays), before: start)
        // Where the series has to be computed from: after what is cached, or far enough back to settle.
        let computeFrom = past.last.flatMap { calendar.date(byAdding: .day, value: 1, to: $0.day) }
            ?? day(-Self.uncachedDays)

        let activities = try await stores.activityStore.activities(in: computeFrom...day(1).addingTimeInterval(-1))
        let workouts = try await stores.workoutStore.workouts()
        let workoutsByID = Dictionary(workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let estimator = await model.refinedEstimator()
        let loads = DailyLoadSeries().days(
            activities: activities, plans: plans, workouts: Array(workoutsByID.values), races: races,
            estimator: estimator,
            calculators: [ExponentialTRIMPCalculator(), ImportedLoadCalculator(), DurationRPECalculator()],
            athlete: athlete, today: today
        ).filter { $0.day >= computeFrom && $0.day <= end }
        let loadsByDay = Dictionary(loads.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        // After cached days the series goes on without a gap. Without them it starts at the first load,
        // so that the days before it don't count as history.
        var cursor = past.isEmpty ? (loads.first?.day ?? start) : computeFrom
        var series: [DayLoad] = []
        while cursor <= end {
            series.append(loadsByDay[cursor] ?? DayLoad(day: cursor, load: 0, isProjected: cursor >= start))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor), next > cursor else { break }
            cursor = next
        }
        let metrics = past + FitnessMetricsCalculator().metrics(
            for: series, parameters: model.parameters,
            seed: past.last.map { (ctl: $0.ctl, atl: $0.atl) },
            recentLoads: past.map(\.load)
        )

        // The list reads no samples. Taken a week further back than the plans, for one done ahead of its day.
        let done = try await stores.activityStore.activityListItems(
            in: day(-Self.cachedDays - 7)...start.addingTimeInterval(-1)
        )
        let notUploaded = try await notUploaded(from: day(-Self.cachedDays), before: start, listed: Set(done.map(\.id)))
        let sessions = runs(
            done: done, planned: pending + notUploaded, workouts: workoutsByID, from: start, calendar: calendar
        )
        // No cycles: only the paradigm rules read them.
        let findings = PlanEvaluator().evaluate(metrics, races: races, sessions: sessions)
            .findings.filter { $0.day >= start && $0.day <= end }
        return Check(
            issues: PlanIssue.group(findings, races: races, calendar: calendar),
            notUploadedCount: notUploaded.count
        )
    }

    /// The plans before `start` linked to a completed workout that hasn't been uploaded here.
    /// - Parameter listed: The completed workouts already known to be here.
    private func notUploaded(from: Date, before start: Date, listed: Set<UUID>) async throws -> [PlannedActivity] {
        let linked = try await model.stores.activePlannedActivities(in: from...start.addingTimeInterval(-1))
            .filter { plan in plan.date < start && plan.completedActivityID.map { !listed.contains($0) } ?? false }
        // Only a workout done well away from its plan is fetched whole.
        let elsewhere = try await model.stores.activityStore.activities(ids: linked.compactMap(\.completedActivityID))
        return linked.filter { plan in plan.completedActivityID.map { elsewhere[$0] == nil } ?? false }
    }

    /// The settled days of the fitness cache before `start`, up to where it is waiting to be recomputed.
    private func cachedMetrics(from: Date, before start: Date) async throws -> [FitnessMetrics] {
        guard let cache = model.stores.fitnessMetricsCacheStore else { return [] }
        let cached = try await cache.cachedMetrics(in: from...start.addingTimeInterval(-1))
        let stale = try await cache.dirtyWatermark() ?? .distantFuture
        return cached.filter { $0.day < min(stale, start) }.sorted { $0.day < $1.day }
    }

    /// The runs done lately and those planned, for the longest-run rule, which reads only their day and
    /// length. A planned run done but not uploaded counts as planned: leaving it out would make the next
    /// long run look like a jump. The paradigm rules aren't run: a stored plan doesn't say which paradigm made it.
    private func runs(
        done: [ActivityListItem], planned: [PlannedActivity], workouts: [UUID: StructuredWorkout], from start: Date,
        calendar: Calendar
    ) -> [PlanSession] {
        let lookBack = PlanGuardrails().longestRunLookBackDays
        let since = calendar.date(byAdding: .day, value: -lookBack, to: start) ?? start
        let recent = done
            .filter { $0.sport == .running && $0.start >= since && $0.start < start }
            .map { PlanSession(day: calendar.startOfDay(for: $0.start), seconds: $0.duration, intensity: .low, speed: .slow) }
        let classifier = PlannedIntensityClassifier()
        let coming = planned.compactMap { plan -> PlanSession? in
            guard let workout = workouts[plan.workoutID], workout.sport == .running else { return nil }
            return classifier.session(on: calendar.startOfDay(for: plan.date), for: workout, athlete: model.athlete)
        }
        return recent + coming
    }
}
