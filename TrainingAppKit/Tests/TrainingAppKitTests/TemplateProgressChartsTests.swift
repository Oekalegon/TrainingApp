import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Template progression charts (IOS-134)")
struct TemplateProgressChartsTests {
    private let origin = Date(timeIntervalSince1970: 1_700_000_000)
    private let template = WorkoutTemplate(
        name: "Tempo", sport: .running,
        parameters: [WorkoutTemplateParameter(key: "duration", name: "Duration", unit: .minutes, defaultValue: 2400)],
        blocks: [TemplateBlock(steps: [TemplateStep(kind: .work, goal: .time(.parameter("duration")), target: .heartRateZone(3))])])

    private func makeModel() async throws -> (InMemoryStore, TrainingModel) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store)
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        try await store.save(athlete)
        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: origin.addingTimeInterval(-86_400)...origin.addingTimeInterval(86_400 * 10), asOf: origin)
        return (store, model)
    }

    /// A done run of the template: a 10-minute climb at `speed` m/s, with `watts` when given.
    private func addRun(
        _ model: TrainingModel, store: InMemoryStore, days: Double, minutes: Double = 40, speed: Double = 3, watts: Double? = nil
    ) async throws -> PlannedActivity {
        let workout = try template.instantiate(values: ["duration": minutes * 60])
        let start = origin.addingTimeInterval(days * 86_400)
        let times = stride(from: 0, through: 600, by: 5).map { start.addingTimeInterval(Double($0)) }
        var activity = Activity(
            source: .manual, sport: .running, start: start, duration: 600,
            speed: times.map { SpeedSample(time: $0, metersPerSecond: speed) })
        activity.elevationSamples = times.enumerated().map { ElevationSample(time: $1, meters: 100 + Double($0) * 0.5) }
        if let watts { activity.powerSamples = times.map { PowerSample(time: $0, watts: watts) } }
        try await store.upsert([activity])
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: start, completedActivityID: activity.id)
        try await model.add(plan)
        return plan
    }

    @Test("a plan loads the earlier runs of its template, its own marked, and plots the pace faster-is-higher")
    func loadsRuns() async throws {
        let (store, model) = try await makeModel()
        _ = try await addRun(model, store: store, days: 1, watts: 200)
        let shown = try await addRun(model, store: store, days: 3, minutes: 42, speed: 3.2, watts: 210)
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: shown, scheduler: nil)
        await viewModel.loadProgression(distanceSystem: .metric)
        let charts = try #require(viewModel.progressionCharts)
        #expect(charts.power.map(\.value) == [200, 210])
        #expect(charts.pace.count == 2 && charts.pace[1].value < charts.pace[0].value, "the faster run has fewer seconds a km")
        #expect(charts.pace.map(\.isThisRun) == [false, true])
        let plotted = charts.plottedPace.map(\.value)
        #expect(plotted[1] > plotted[0], "faster is higher")
        #expect(charts.runCount == 2)
        #expect(charts.basis.hasPrefix("2 runs of this workout"))
        #expect(charts.powerSummary == "Average power, 2 runs. First 200 watts, latest 210 watts. This run 210 watts.")
        #expect(charts.paceSummary?.hasPrefix("Grade-adjusted pace, 2 runs. First ") == true)
        #expect(charts.paceSummary?.contains(" This run ") == true, "VoiceOver says which run is the shown one")
        #expect(charts.paceTitle == "Grade-Adjusted Pace (/km)" && charts.powerTitle == "Average Power (W)")
        #expect(charts.basis.contains("every setting within 20 %"), "the footer follows the kit's tolerance")
    }

    @Test("a graph needs two runs; with one there is no card")
    func needsTwo() async throws {
        let (store, model) = try await makeModel()
        let only = try await addRun(model, store: store, days: 1, watts: 200)
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: only, scheduler: nil)
        await viewModel.loadProgression(distanceSystem: .metric)
        #expect(viewModel.progressionCharts == nil)
        #expect(viewModel.progressionHint == "1 earlier run of this workout with similar settings found. The graphs start at 2 runs.")
    }

    @Test("a series without enough runs is left out: power from one run, pace from two")
    func seriesAlone() async throws {
        let (store, model) = try await makeModel()
        _ = try await addRun(model, store: store, days: 1, watts: 200)
        let shown = try await addRun(model, store: store, days: 2)
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: shown, scheduler: nil)
        await viewModel.loadProgression(distanceSystem: .metric)
        let charts = try #require(viewModel.progressionCharts)
        #expect(charts.pace.count == 2)
        #expect(charts.power.isEmpty, "only one run has power")
        #expect(charts.powerSummary == nil)
    }

    @Test("a plan not done yet shows the earlier runs with none marked")
    func futurePlan() async throws {
        let (store, model) = try await makeModel()
        _ = try await addRun(model, store: store, days: 1, watts: 200)
        _ = try await addRun(model, store: store, days: 2, watts: 205)
        let workout = try template.instantiate(values: ["duration": 2400])
        try await model.add(workout)
        let future = PlannedActivity(workoutID: workout.id, date: origin.addingTimeInterval(86_400 * 5))
        try await model.add(future)
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: future, scheduler: nil)
        await viewModel.loadProgression(distanceSystem: .metric)
        let charts = try #require(viewModel.progressionCharts)
        #expect(charts.power.count == 2 && charts.power.allSatisfy { !$0.isThisRun })
        #expect(charts.powerSummary?.contains("This run") == false, "a plan not done has no run of its own")
    }

    @Test("a workout without a template has no card, and a different length of workout is not counted")
    func otherWorkouts() async throws {
        let (store, model) = try await makeModel()
        _ = try await addRun(model, store: store, days: 1, watts: 200)
        let shown = try await addRun(model, store: store, days: 2, minutes: 90, watts: 210)
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: shown, scheduler: nil)
        await viewModel.loadProgression(distanceSystem: .metric)
        #expect(viewModel.progressionCharts == nil, "the 90-minute run stands alone")
        #expect(viewModel.progressionHint?.hasPrefix("1 earlier run") == true, "it finds itself only")

        let plain = StructuredWorkout(name: "Plain", sport: .running, blocks: [])
        try await model.add(plain)
        let plainPlan = PlannedActivity(workoutID: plain.id, date: origin.addingTimeInterval(86_400 * 6))
        try await model.add(plainPlan)
        let plainModel = PlannedWorkoutDetailViewModel(model: model, plan: plainPlan, scheduler: nil)
        await plainModel.loadProgression(distanceSystem: .metric)
        #expect(plainModel.progressionCharts == nil)
        #expect(plainModel.progressionHint == nil, "a workout without a template says nothing")
    }

    @Test("a template never done as a plan says only linked runs count; with graphs there is no hint")
    func hints() async throws {
        let (store, model) = try await makeModel()
        let workout = try template.instantiate(values: ["duration": 2700])
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: origin.addingTimeInterval(86_400 * 4))
        try await model.add(plan)
        let none = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil)
        await none.loadProgression(distanceSystem: .metric)
        #expect(none.progressionCharts == nil)
        #expect(none.progressionHint?.contains("linked to a plan") == true)
        #expect(none.progressionHint?.contains("20 %") == true)

        _ = try await addRun(model, store: store, days: 1, minutes: 45, watts: 200)
        let shown = try await addRun(model, store: store, days: 2, minutes: 45, watts: 210)
        let two = PlannedWorkoutDetailViewModel(model: model, plan: shown, scheduler: nil)
        await two.loadProgression(distanceSystem: .metric)
        #expect(two.progressionCharts != nil && two.progressionHint == nil)
    }

    @Test("a sport without a pace has only the power graph")
    func noPaceMeasure() async throws {
        let (store, model) = try await makeModel()
        _ = try await addRun(model, store: store, days: 1, watts: 200)
        let shown = try await addRun(model, store: store, days: 2, watts: 210)
        let progression = try await model.templateProgression(for: shown)
        let charts = try #require(TemplateProgressCharts(progression: progression, thisActivityID: nil, measure: nil))
        #expect(charts.pace.isEmpty && charts.plottedPace.isEmpty && charts.paceSummary == nil)
        #expect(charts.power.count == 2)
    }
}
