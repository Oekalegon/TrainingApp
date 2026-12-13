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

    @Test("a plan's card expects the load the inspector shows for it")
    func loadAgreesWithInspector() async throws {
        let start = today.addingTimeInterval(-3 * 86400)
        // A hard hour where the plan was easy.
        let done = Activity(
            source: .manual, sport: .running, start: start, duration: 3600,
            heartRate: stride(from: 0.0, through: 3600, by: 5).map {
                HeartRateSample(time: start.addingTimeInterval($0), bpm: 175)
            }
        )
        let athlete = AthleteProfile.fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        let linked = PlannedActivity(workoutID: steady.id, date: done.start, completedActivityID: done.id)
        let coming = PlannedActivity(workoutID: steady.id, date: today.addingTimeInterval(86400))
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, trainingPlanStore: store
        )
        var completed = done
        completed.linkedPlanID = linked.id
        try await store.upsert([steady])
        try await store.upsert([linked, coming])
        try await store.upsert([completed])
        let viewModel = MonthCalendarViewModel(model: TrainingModel(stores: stores, athlete: athlete), today: today)
        await viewModel.load(asOf: today)
        let entry = try #require(
            viewModel.weeks(asOf: today).flatMap(\.days).flatMap(\.entries).first { $0.status == .planned }
        )

        let details = try #require(await viewModel.details(of: entry))
        guard case .planned(let planned) = details.content else {
            Issue.record("not a planned workout")
            return
        }
        #expect(entry.load == planned.detail.summary.load)
        // Refined by the completed plan, so not the plain estimate.
        let plain = TRIMPPlanEstimator().estimatedLoad(for: steady, athlete: athlete).value
        #expect(entry.load != plain)
    }

    @Test("a changed load override or workout refreshes a cached card")
    func summaryCache() async throws {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, trainingPlanStore: store
        )
        var plan = PlannedActivity(workoutID: steady.id, date: today.addingTimeInterval(86400), expectedLoadOverride: 70)
        try await store.upsert([steady])
        try await store.upsert([plan])
        let viewModel = MonthCalendarViewModel(model: TrainingModel(stores: stores, athlete: .fixture()), today: today)
        await viewModel.load(asOf: today)
        let before = viewModel.weeks(asOf: today).flatMap(\.days).flatMap(\.entries).first
        #expect(before?.load == 70)

        plan.expectedLoadOverride = 90
        try await store.upsert([plan])
        await viewModel.load(asOf: today)

        #expect(viewModel.weeks(asOf: today).flatMap(\.days).flatMap(\.entries).first?.load == 90)
    }
}
#endif
