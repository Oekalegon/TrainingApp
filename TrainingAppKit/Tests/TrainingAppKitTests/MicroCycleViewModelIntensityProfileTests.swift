import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Intensity profile on the cards (IOS-106)")
struct MicroCycleViewModelIntensityProfileTests {
    private func day(_ offset: Int) -> Date {
        Date(timeIntervalSince1970: 1_700_000_000 + Double(offset) * 86400)
    }

    private func makeViewModel() -> (MicroCycleViewModel, TrainingModel, InMemoryStore) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store
        )
        let athlete = AthleteProfile.fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        let model = TrainingModel(stores: stores, athlete: athlete)
        return (MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(2)), model, store)
    }

    private func workout(zone: Int) -> StructuredWorkout {
        StructuredWorkout(
            name: "Run", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1200), target: .heartRateZone(zone))])]
        )
    }

    @Test("a planned card has its run's profile, which follows an edit of the workout; a missed card has none")
    func plannedCards() async throws {
        let (viewModel, model, store) = makeViewModel()
        var run = workout(zone: 2)
        try await model.add(run, asOf: day(2))
        let upcoming = PlannedActivity(workoutID: run.id, date: day(3))
        let missed = PlannedActivity(workoutID: run.id, date: day(1))
        try await model.add(upcoming, asOf: day(2))
        try await model.add(missed, asOf: day(2))
        await viewModel.load(asOf: day(2))

        #expect(viewModel.plannedCardContent(for: upcoming, asOf: day(2)).profile?.bars.map(\.zone) == [.aerobic])
        #expect(viewModel.plannedCardContent(for: missed, asOf: day(2)).profile == nil)

        // Edited in place, so no count changes.
        run.blocks = workout(zone: 5).blocks
        try await store.upsert([run])
        await viewModel.load(asOf: day(2))
        #expect(viewModel.plannedCardContent(for: upcoming, asOf: day(2)).profile?.bars.map(\.zone) == [.anaerobic])
    }

    @Test("a done card has its run's profile, which follows a change of the athlete's zones")
    func doneCards() async throws {
        let (viewModel, model, _) = makeViewModel()
        let start = day(1)
        let samples = stride(from: 0.0, through: 1200, by: 5).map {
            HeartRateSample(time: start.addingTimeInterval($0), bpm: 140)
        }
        let run = Activity(source: .healthKit(UUID()), sport: .running, start: start, duration: 1200, heartRate: samples)

        #expect(viewModel.activityCardContent(for: run).profile?.bars.map(\.zone) == [.aerobic])

        try await model.updateAthlete(asOf: day(2)) { athlete in
            var athlete = athlete
            athlete.heartRateZoneHistory = [HeartRateZoneSettings(
                effectiveDate: .distantPast, restingHeartRateBPM: 50, maxHeartRateBPM: 150
            )]
            return athlete
        }
        #expect(viewModel.activityCardContent(for: run).profile?.bars.map(\.zone) == [.anaerobic])
    }
}
