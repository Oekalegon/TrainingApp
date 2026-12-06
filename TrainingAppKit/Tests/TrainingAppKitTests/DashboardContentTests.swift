import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("DashboardContent (IOS-111)")
struct DashboardContentTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }()

    /// 1 June 2026 at 12:00, plus `offset` days.
    private func day(_ offset: Int, hour: Int = 12) -> Date {
        let first = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: hour))!
        return calendar.date(byAdding: .day, value: offset, to: first)!
    }

    private var today: Date { day(0) }

    private func plan(_ offset: Int, completed: Bool = false) -> PlannedActivity {
        var plan = PlannedActivity(workoutID: UUID(), date: day(offset))
        if completed { plan.completedActivityID = UUID() }
        return plan
    }

    private func activity(_ offset: Int, hour: Int = 8) -> Activity {
        Activity(source: .manual, sport: .running, start: day(offset, hour: hour), duration: 1800)
    }

    @Test("the next workout is the earliest one still open, from today up to seven days ahead")
    func nextPlan() {
        let plans = [plan(3), plan(1), plan(-1), plan(0, completed: true), plan(9)]

        #expect(DashboardContent.nextPlan(in: plans, asOf: today, calendar: calendar)?.date == day(1))
    }

    @Test("a workout planned for today is next, and the seventh day ahead still counts")
    func nextPlanBoundaries() {
        #expect(DashboardContent.nextPlan(in: [plan(0, completed: false)], asOf: today, calendar: calendar)?.date == day(0))
        #expect(DashboardContent.nextPlan(in: [plan(7)], asOf: today, calendar: calendar) != nil)
        #expect(DashboardContent.nextPlan(in: [plan(8)], asOf: today, calendar: calendar) == nil)
        #expect(DashboardContent.nextPlan(in: [], asOf: today, calendar: calendar) == nil)
    }

    @Test("the latest activities are the three that started last, newest first, none from the future")
    func latestActivities() {
        let activities = [activity(-5), activity(-1), activity(-9), activity(-2), activity(2), activity(0, hour: 9)]
        let latest = DashboardContent.latestActivities(in: activities, asOf: day(0, hour: 10))

        #expect(latest.map(\.start) == [day(0, hour: 9), day(-1, hour: 8), day(-2, hour: 8)])
        #expect(DashboardContent.latestActivities(in: [activity(-1)], asOf: today).count == 1)
        #expect(DashboardContent.latestActivities(in: [], asOf: today).isEmpty)
    }

    @Test("the first race is the one on the earliest day from today, the more important of two on one day")
    func firstRace() {
        let races = [
            Race(name: "Past", date: day(-1), priority: .primary),
            Race(name: "Later", date: day(40), priority: .primary),
            Race(name: "B on the day", date: day(10), priority: .secondary),
            Race(name: "A on the day", date: day(10), priority: .primary),
        ]

        #expect(DashboardContent.firstRace(in: races, asOf: today, calendar: calendar)?.name == "A on the day")
        #expect(DashboardContent.firstRace(in: [Race(name: "Today", date: day(0, hour: 8), priority: .tertiary)], asOf: today, calendar: calendar)?.name == "Today")
        #expect(DashboardContent.firstRace(in: [races[0]], asOf: today, calendar: calendar) == nil)
    }

    @Test("days to go count whole days, said in words")
    func daysToGo() {
        func text(_ offset: Int) -> String {
            Race(name: "R", date: day(offset, hour: 7), priority: .primary).daysToGoText(asOf: today, calendar: calendar)
        }

        #expect(text(0) == "Today")
        #expect(text(1) == "Tomorrow")
        #expect(text(36) == "In 36 days")
    }

    @Test("the content is read from the stores, activities back a month at a time until there are three")
    func readFromStores() async throws {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store
        )
        let model = TrainingModel(stores: stores, athlete: AthleteProfile.fixture())
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: today)
        let workout = StructuredWorkout(
            name: "Easy", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(2))])]
        )
        try await model.add(workout)
        try await model.add(PlannedActivity(workoutID: workout.id, date: day(2)))
        try await model.add(Race(name: "Marathon", date: day(90), priority: .primary))
        // Older than the first month, so that one step back isn't enough.
        try await store.upsert([activity(-70), activity(-65), activity(-40), activity(-39)])

        let content = try await viewModel.dashboardContent(asOf: today)

        #expect(content.nextPlan?.date == day(2))
        #expect(content.race?.name == "Marathon")
        #expect(content.activities.map(\.start) == [day(-39, hour: 8), day(-40, hour: 8), day(-65, hour: 8)])
        // Loaded for the cards: the oldest of them is among the model's.
        #expect(model.activities.contains { $0.start == day(-65, hour: 8) })
    }
}
