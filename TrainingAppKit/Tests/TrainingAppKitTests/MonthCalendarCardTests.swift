#if os(macOS)
import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Mac calendar cards (IOS-101)")
struct MonthCalendarCardTests {
    /// Tuesday 14 November 2023, 22:13 UTC.
    private let today = Date(timeIntervalSince1970: 1_700_000_000)

    private let steady = StructuredWorkout(
        name: "Steady", sport: .running,
        blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(3600), target: .heartRateZone(2))])]
    )

    private func entries(plans: [PlannedActivity], activities: [Activity] = []) async throws -> [MonthCalendarViewModel.Entry] {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, trainingPlanStore: store
        )
        try await store.upsert([steady])
        try await store.upsert(plans)
        try await store.upsert(activities)
        let viewModel = MonthCalendarViewModel(model: TrainingModel(stores: stores, athlete: .fixture()), today: today)
        await viewModel.load(asOf: today)
        return viewModel.weeks(asOf: today).flatMap(\.days).flatMap(\.entries)
    }

    @Test("a done workout's card has its time, climb and load, with its plan's values to put under them")
    func done() async throws {
        let activity = Activity(
            source: .manual, sport: .running, start: today.addingTimeInterval(-86400), duration: 3000,
            distanceMeters: 9000, elevation: ElevationStats(gainMeters: 240, lossMeters: 240, minMeters: 0, maxMeters: 240),
            perceivedExertion: 5
        )
        let plan = PlannedActivity(
            workoutID: steady.id, date: activity.start, expectedLoadOverride: 60, completedActivityID: activity.id
        )
        let entry = try #require(try await entries(plans: [plan], activities: [activity]).first)

        #expect(entry.status == .completed)
        #expect(entry.title == "Steady")
        #expect(entry.start == activity.start)
        #expect(entry.climbMeters == 240)
        #expect((entry.load ?? 0) > 0)
        #expect(entry.isLoadEstimated)
        #expect(entry.planned?.duration == 3600)
        #expect(entry.planned?.load == 60)
        #expect(entry.plannedCardFigures?.load == "60")
        #expect(entry.cardAccessibilityLabel.contains("planned"))
    }

    @Test("a planned workout's card expects a load; a missed one has none, and no intensity")
    func plannedAndMissed() async throws {
        let found = try await entries(plans: [
            PlannedActivity(workoutID: steady.id, date: today.addingTimeInterval(86400), expectedLoadOverride: 70),
            PlannedActivity(workoutID: steady.id, date: today.addingTimeInterval(-86400), expectedLoadOverride: 50),
        ])
        let planned = try #require(found.first { $0.status == .planned })
        let missed = try #require(found.first { $0.status == .missed })

        #expect(planned.cardFigures.load == "70")
        #expect(planned.start == nil)
        #expect(planned.intensity != nil)
        #expect(missed.cardFigures.load == nil)
        #expect(missed.intensity == nil)
        #expect(missed.cardFigures.duration != nil)
    }

    @Test("narrow cards wrap their figure columns")
    func wrapping() {
        let columns: [WorkoutFigures.Column] = [.duration, .distance, .climb, .load]
        #expect(WorkoutFigures.groups(columns, columnsPerRow: nil) == [columns])
        #expect(WorkoutFigures.groups(columns, columnsPerRow: 2) == [[.duration, .distance], [.climb, .load]])
        #expect(WorkoutFigures.groups([.duration, .distance, .load], columnsPerRow: 2) == [[.duration, .distance], [.load]])
        #expect(WorkoutFigures.groups([], columnsPerRow: 2).isEmpty)
    }
}
#endif
