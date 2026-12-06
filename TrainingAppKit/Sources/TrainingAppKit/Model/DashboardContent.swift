import Foundation
import TrainingCore

/// What the Dashboard shows below its plan and form cards (IOS-111, see `docs/design/ios-redesign.md`): the next planned
/// workout, the latest activities and the first race.
struct DashboardContent: Equatable, Sendable {
    /// How many days the next workout may lie ahead, today included: today and the six days after it.
    static let daysAhead = 7
    /// How many of the latest activities the Dashboard lists.
    static let activityCount = 3

    /// The next planned workout within ``daysAhead`` days; `nil` when there is none.
    var nextPlan: PlannedActivity?
    /// The latest activities, the newest first; at most ``activityCount``.
    var activities: [Activity]
    /// The next race of any priority; `nil` when none is planned.
    var race: Race?

    /// The first planned workout from `today` on, within ``daysAhead`` days: one an activity hasn't completed, and whose
    /// day hasn't passed. Of several on one day the earliest by its time, then by id so that the choice doesn't change
    /// between launches (plans have no order of their own).
    static func nextPlan(in plans: [PlannedActivity], asOf today: Date, calendar: Calendar) -> PlannedActivity? {
        let first = calendar.startOfDay(for: today)
        guard let last = calendar.date(byAdding: .day, value: daysAhead - 1, to: first) else { return nil }
        return plans
            .filter { plan in
                let day = calendar.startOfDay(for: plan.date)
                return plan.completedActivityID == nil && first <= day && day <= last
            }
            .min { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
    }

    /// The ``activityCount`` activities that started last, the newest first; none that starts after `today`.
    static func latestActivities(in activities: [Activity], asOf today: Date) -> [Activity] {
        Array(activities.filter { $0.start <= today }.sorted { $0.start > $1.start }.prefix(activityCount))
    }

    /// The race on the earliest day from `today` on; of two on one day the more important, then by name.
    static func firstRace(in races: [Race], asOf today: Date, calendar: Calendar) -> Race? {
        let first = calendar.startOfDay(for: today)
        return races
            .filter { calendar.startOfDay(for: $0.date) >= first }
            .min {
                let (lhs, rhs) = (calendar.startOfDay(for: $0.date), calendar.startOfDay(for: $1.date))
                return (lhs, $0.priority.rank, $0.name) < (rhs, $1.priority.rank, $1.name)
            }
    }
}

extension MicroCycleViewModel {
    /// How far back, in days, ``dashboardContent(asOf:)`` looks for the latest activities, a month at a time.
    private static let activityLookback = (stepDays: 30, steps: 12)
    /// How far ahead, in days, it looks for the first race.
    private static let raceLookahead = 3 * 366

    /// Reads what the Dashboard lists from the stores and, when the model lacks what its cards need, loads it, the form card's days with it.
    ///
    /// The model holds only the days around the week shown, so the cards' sources are fetched directly: the next week of
    /// plans, the first race within three years, and the list items of activities a month at a time back from `today`
    /// until there are enough (at most a year back), of which only the three latest are fetched whole. When the model
    /// lacks one of them, or the form card's days, its loaded days are widened to cover them
    /// (``loadWindow(covering:asOf:)``), so the cards' content (load, intensity, the linked plan) comes from the same
    /// code as the week screen's. In the usual case, everything being around today, nothing is loaded.
    ///
    /// - Throws: What the stores throw, so that a failed read isn't taken for "nothing there".
    func dashboardContent(asOf today: Date = .now) async throws -> DashboardContent {
        let calendar = self.calendar
        let day = calendar.startOfDay(for: today)
        let ahead = calendar.date(byAdding: .day, value: DashboardContent.daysAhead, to: day) ?? day
        let plans = try await model.stores.activePlannedActivities(in: day...ahead)
        let farAhead = calendar.date(byAdding: .day, value: Self.raceLookahead, to: day) ?? day
        let races = try await model.stores.raceStore.races(in: day...farAhead)

        // The list items first, to find the three; only those are fetched whole.
        var items: [ActivityListItem] = []
        var upper = today
        for _ in 0..<Self.activityLookback.steps {
            let lower = calendar.date(byAdding: .day, value: -Self.activityLookback.stepDays, to: calendar.startOfDay(for: upper)) ?? upper
            let step = try await model.stores.activityStore.activityListItems(in: lower...upper)
            // A range includes both ends, so an activity on the boundary comes twice.
            let known = Set(items.map(\.id))
            items += step.filter { !known.contains($0.id) }
            if items.filter({ $0.start <= today }).count >= DashboardContent.activityCount { break }
            upper = lower
        }
        let latestIDs = items.filter { $0.start <= today }.sorted { $0.start > $1.start }
            .prefix(DashboardContent.activityCount).map(\.id)
        let fetched = try await model.stores.activityStore.activities(ids: Array(latestIDs))
        let found = latestIDs.compactMap { fetched[$0] }
        let content = DashboardContent(
            nextPlan: DashboardContent.nextPlan(in: plans, asOf: today, calendar: calendar),
            activities: DashboardContent.latestActivities(in: found, asOf: today),
            race: DashboardContent.firstRace(in: races, asOf: today, calendar: calendar)
        )
        // Only when the model lacks something the cards read: a load replaces its days with the union of its range and
        // the week's, and recomputes the metrics over all of them.
        let formWindow = FormGraph.window(around: today, calendar: calendar)
        let modelActivities = Set(model.activities.map(\.id))
        let missing = content.activities.contains { !modelActivities.contains($0.id) }
            || content.nextPlan.map { next in !model.plans.contains { $0.id == next.id } } ?? false
            || !formGraph(in: formWindow, asOf: today).coversWindow
        guard missing else { return content }
        // The form card's days too, so that loading them apart doesn't drop whichever came first.
        let formDays = FormGraph.metricsRange(for: formWindow, calendar: calendar)
        let earliest = content.activities.last.map { calendar.startOfDay(for: $0.start) } ?? day
        await loadWindow(
            covering: min(earliest, day, formDays.lowerBound)...max(ahead, formDays.upperBound), asOf: today
        )
        return content
    }
}
