import Foundation
import TrainingCore

extension MonthCalendarViewModel {
    /// What is known about the workouts behind the linked plans up to the end of the graph.
    struct LinkedHistory {
        /// Ids of completed workouts this device has.
        let uploaded: Set<UUID>
        /// Plans done whose workout this device lacks.
        let notUploaded: [PlannedActivity]
        let hasWorkouts: Bool
    }

    /// How far before the graph a workout that wasn't uploaded still marks the graph: by then its part in
    /// fitness (a 42-day average) has faded to about a hundredth.
    private static let lookBack: TimeInterval = 182 * 86_400

    func linkedHistory(before range: ClosedRange<Date>) async throws -> LinkedHistory {
        let since = range.lowerBound.addingTimeInterval(-Self.lookBack)
        let linked = try await model.stores.activePlannedActivities(in: since...range.upperBound)
            .filter { $0.completedActivityID != nil }
        // The list reads no samples; only a workout done well away from its plan is fetched whole.
        let listed = try await model.stores.activityStore.activityListItems(
            in: since.addingTimeInterval(-7 * 86_400)...range.upperBound
        )
        var uploaded = Set(listed.map(\.id)).union(model.activities.map(\.id))
        let elsewhere = (linked + model.plans).compactMap(\.completedActivityID).filter { !uploaded.contains($0) }
        uploaded.formUnion(try await model.stores.activityStore.activities(ids: Array(Set(elsewhere))).keys)
        return LinkedHistory(
            uploaded: uploaded,
            notUploaded: linked.filter { plan in plan.completedActivityID.map { !uploaded.contains($0) } ?? false },
            hasWorkouts: !listed.isEmpty || !model.activities.isEmpty
        )
    }

    func makeGraph(in range: ClosedRange<Date>, history: LinkedHistory, asOf today: Date) async -> FitnessGraph {
        let calendar = self.calendar
        let calculator = StatisticsCalculator(estimator: await model.refinedEstimator())
        let week = MicroCycleViewModel.weekStart(containing: today, calendar: calendar)
        let weekEnd = calendar.date(byAdding: .day, value: 7, to: week) ?? week
        return FitnessGraph(
            days: range,
            metrics: model.metrics.filter { range.contains($0.day) }.sorted { $0.day < $1.day },
            loads: DailyLoadSplit.make(
                activities: model.activities, plans: model.plans, workouts: model.workouts, athlete: model.athlete,
                in: range, calendar: calendar, calculator: calculator, asOf: today
            ),
            races: MicroCycleViewModel.chartRaces(model.races, in: range, calendar: calendar),
            currentWeek: range.contains(today) ? week...weekEnd : nil,
            incompleteFrom: history.notUploaded.map { calendar.startOfDay(for: $0.date) }.min(),
            notUploadedCount: history.notUploaded.count,
            hasHistory: history.hasWorkouts,
            weekStarts: stride(from: 0, to: 70, by: 7)
                .compactMap { calendar.date(byAdding: .day, value: $0, to: range.lowerBound) }
                .filter(range.contains)
        )
    }

    /// Brings the graph up to date after a change to the plans, which the model has already taken in.
    func refreshGraph(asOf today: Date) async {
        let range = graphRange()
        guard let history = try? await linkedHistory(before: range) else { return }
        uploaded = history.uploaded
        graph = await makeGraph(in: range, history: history, asOf: today)
    }

    /// What the graph says about itself, `nil` when there is nothing to warn about.
    var graphNote: String? {
        guard let graph else { return nil }
        if !graph.hasHistory {
            return "No completed workouts here yet: upload them from your iPhone."
        }
        guard let from = graph.incompleteFrom else { return nil }
        let day = from.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.wide))
        let workouts = graph.notUploadedCount == 1 ? "1 workout" : "\(graph.notUploadedCount) workouts"
        return "Incomplete from \(day): \(workouts) not uploaded."
    }
}
