import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("MicroCycleViewModel form graph (IOS-102)")
struct MicroCycleViewModelFormGraphTests {
    private let athlete = AthleteProfile.fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)

    private var calendar: Calendar { MicroCycleViewModel.calendar(for: athlete) }

    private var today: Date { calendar.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000)) }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: today)!
    }

    private func run(daysAgo: Int) -> Activity {
        let start = day(-daysAgo).addingTimeInterval(8 * 3600)
        let samples = stride(from: 0.0, through: 3600, by: 5).map {
            HeartRateSample(time: start.addingTimeInterval($0), bpm: 150)
        }
        return Activity(source: .healthKit(UUID()), sport: .running, start: start, duration: 3600, heartRate: samples)
    }

    /// A loaded week view with one run 60 days back. With the metrics cache, as in the app: a workout before
    /// the loaded days still counts.
    private func makeViewModel() async throws -> (MicroCycleViewModel, TrainingModel, FailingActivityStore) {
        let store = InMemoryStore()
        try await store.upsert([run(daysAgo: 60)])
        let activities = FailingActivityStore(base: store)
        let stores = StoreSet(
            activityStore: activities, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, fitnessMetricsCacheStore: store
        )
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: today)
        await viewModel.load(asOf: today)
        return (viewModel, model, activities)
    }

    @Test("the week view's own load doesn't cover the default window, and loading it does")
    func loadsTheWindow() async throws {
        let (viewModel, _, _) = try await makeViewModel()
        #expect(!viewModel.formGraph(asOf: today).coversWindow)

        await viewModel.loadFormGraph(asOf: today)
        let graph = viewModel.formGraph(asOf: today)

        #expect(graph.coversWindow)
        #expect(graph.window == FormGraph.window(around: today, calendar: calendar))
        #expect(graph.days.count == FormGraph.daysBeforeToday + 1 + FormGraph.daysAfterToday)
        #expect(graph.todayFigures != nil)
        for point in graph.days {
            #expect(point.form == viewModel.metrics(on: point.day)?.tsb)
        }
    }

    @Test("a window of its own is loaded, also one a year ahead")
    func customWindow() async throws {
        let (viewModel, _, _) = try await makeViewModel()
        let window = day(360)...day(370)

        await viewModel.loadFormGraph(in: window, asOf: today)
        let graph = viewModel.formGraph(in: window, asOf: today)

        #expect(graph.coversWindow)
        #expect(graph.days.count == 11)
        #expect(graph.past.isEmpty)
    }

    @Test("a narrower load afterwards shows as a window that isn't covered, until it is loaded again")
    func narrowerLoad() async throws {
        let (viewModel, _, _) = try await makeViewModel()
        await viewModel.loadFormGraph(asOf: today)

        await viewModel.load(asOf: today)

        #expect(!viewModel.formGraph(asOf: today).coversWindow)
        await viewModel.loadFormGraph(asOf: today)
        #expect(viewModel.formGraph(asOf: today).coversWindow)
    }

    @Test("a plan added afterwards is in the graph without another load")
    func followsTheModel() async throws {
        let (viewModel, model, _) = try await makeViewModel()
        await viewModel.loadFormGraph(asOf: today)
        let before = viewModel.formGraph(asOf: today)
        let workout = StructuredWorkout(
            id: UUID(), name: "Run", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(3600), target: .heartRateZone(4))])]
        )

        try await model.add(workout, asOf: today)
        try await model.add(PlannedActivity(workoutID: workout.id, date: day(1)), asOf: today)

        let after = viewModel.formGraph(asOf: today)
        let earlier = try #require(before.days.first { $0.day == day(2) })
        let later = try #require(after.days.first { $0.day == day(2) })
        #expect(after.todayFigures == before.todayFigures)
        #expect(later.fatigue > earlier.fatigue)
    }

    @Test("a load that fails leaves the window not covered")
    func failedLoad() async throws {
        let (viewModel, _, activities) = try await makeViewModel()
        await activities.setFailsRangeReads(true)

        await viewModel.loadFormGraph(asOf: today)

        #expect(!viewModel.formGraph(asOf: today).coversWindow)
    }
}
