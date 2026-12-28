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
            calculators: FitnessProjection.calculators,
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
        let lookBack = PlanGuardrails().longestRunLookBackDays
        let sessions = PlanRunSessions.runs(
            done: done, planned: pending + notUploaded, dayPlans: plans + notUploaded, workouts: workoutsByID,
            since: calendar.date(byAdding: .day, value: -lookBack, to: start) ?? start, before: start,
            athlete: athlete, calendar: calendar
        )
        // The paradigm rules judge against what the active plan was made with; a plan made by hand has none.
        let active = try await stores.trainingPlanStore?.trainingPlans().canonicalActivePlan
        let paradigm = active?.paradigm
        let cycles = paradigm == nil ? [] : try await stores.activeCycles(in: start...end)
        let evaluation = PlanEvaluator().evaluate(
            metrics, races: races, cycles: cycles, sessions: sessions, paradigm: paradigm,
            targetRace: allRaces.first { $0.id == active?.targetRaceID }
        )
        // Completed plans count towards a day's runs, so the running days are checked against all of them.
        let weekdays = PlanEvaluator().weekdayFindings(plans: plans, workouts: workouts, athlete: athlete, from: start)
        let findings = (fromToday(evaluation.findings, cycles: cycles, start: start) + weekdays)
            .filter { $0.day >= start && $0.day <= end }
        return Check(
            issues: PlanIssue.group(findings, races: races, calendar: calendar),
            notUploadedCount: notUploaded.count
        )
    }

    /// A micro-cycle's findings are dated at its first day. Too many hard sessions in the one going on is moved to
    /// `start`, to stay in the list. Intensity distribution is only judged for micro-cycles that begin after `start`: the
    /// runs done in one are only known by their time and count as easy, and today's aren't read at all.
    private func fromToday(_ findings: [PlanFinding], cycles: [TrainingCycle], start: Date) -> [PlanFinding] {
        findings.compactMap { finding in
            if finding.rule == .intensityDistribution { return finding.day > start ? finding : nil }
            guard finding.rule == .hardSessionsPerMicro, finding.day < start,
                  cycles.contains(where: {
                      $0.level == .micro && $0.dateRange.lowerBound == finding.day && $0.dateRange.contains(start)
                  })
            else { return finding }
            return PlanFinding(
                day: start, rule: finding.rule, severity: finding.severity, value: finding.value,
                threshold: finding.threshold, subject: finding.subject
            )
        }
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
}
