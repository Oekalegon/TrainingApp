import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Week screen (IOS-107)")
struct WeekScreenTests {
    /// Wednesday 10 June 2026, UTC; its week starts on Monday the 8th.
    private let today = Date(timeIntervalSince1970: 1_781_049_600)

    private func day(_ offset: Int) -> Date {
        today.addingTimeInterval(Double(offset) * 86400)
    }

    private func make() -> (InMemoryStore, MicroCycleViewModel) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, fitnessMetricsCacheStore: store
        )
        let model = TrainingModel(stores: stores, athlete: AthleteProfile.fixture(timeZoneIdentifier: "UTC"))
        return (store, MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: today))
    }

    @Test("the workouts list has only the days with an activity, an unmatched plan or a race, in order")
    func workoutDays() async throws {
        let (store, viewModel) = make()
        let workout = StructuredWorkout(name: "Easy", sport: .running, blocks: [])
        try await store.upsert([workout])
        try await store.upsert([Activity(source: .manual, sport: .running, start: day(-2), duration: 1800)])
        try await store.upsert([
            PlannedActivity(workoutID: workout.id, date: day(1)),
            PlannedActivity(workoutID: workout.id, date: day(2), completedActivityID: UUID()),
        ])
        try await store.upsert([Race(name: "10K", date: day(4), priority: .secondary)])
        await viewModel.load(asOf: today)

        let days = viewModel.workoutDays(for: viewModel.displayedPeriodStart)

        let calendar = viewModel.athleteCalendar
        #expect(days.map(\.date) == [day(-2), day(1), day(4)].map { calendar.startOfDay(for: $0) })
        #expect(days.map(\.activities.count) == [1, 0, 0])
        #expect(days.map(\.plans.count) == [0, 1, 0])
        #expect(days.map(\.races.count) == [0, 0, 1])
        #expect(viewModel.workoutDays(for: viewModel.periodDates(offsetPeriods: 1)[0]).isEmpty)
    }

    @Test("a period counts as loaded only once all its days are, also one without anything in it")
    func isLoaded() async {
        let (_, viewModel) = make()
        let shown = viewModel.period(startingAt: viewModel.displayedPeriodStart)
        #expect(!viewModel.isLoaded(shown))

        await viewModel.load(asOf: today)

        #expect(viewModel.isLoaded(shown))
        #expect(!viewModel.isLoaded(viewModel.period(startingAt: day(700))))
    }

    @Test("the add button's day is today, also from a past week, and a coming week's first day")
    func addEntryDate() {
        let (_, viewModel) = make()
        let startOfToday = viewModel.athleteCalendar.startOfDay(for: today)
        #expect(viewModel.addEntryDate(asOf: today) == startOfToday)

        viewModel.goToPreviousPeriod()
        #expect(viewModel.addEntryDate(asOf: today) == startOfToday)

        viewModel.goToNextPeriod()
        viewModel.goToNextPeriod()
        #expect(viewModel.addEntryDate(asOf: today) == viewModel.displayedPeriodStart)
    }

    @Test("a neighbouring period gets its own dates under the title")
    func periodDateRange() {
        let (_, viewModel) = make()
        let shown = viewModel.displayedPeriodDateRangeDescription
        let next = viewModel.periodDates(offsetPeriods: 1)[0]

        let description = viewModel.periodDateRangeDescription(for: next)
        viewModel.goToNextPeriod()

        #expect(description != shown)
        #expect(description == viewModel.displayedPeriodDateRangeDescription)
    }
}
