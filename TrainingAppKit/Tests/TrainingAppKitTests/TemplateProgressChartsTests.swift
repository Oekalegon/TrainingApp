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

    /// What the activity screen shows for the activity that completed `plan`.
    private func shown(_ plan: PlannedActivity, store: InMemoryStore, model: TrainingModel) async throws -> TemplateProgressResult? {
        let id = try #require(plan.completedActivityID)
        let activity = try #require(try await store.activities(ids: [id])[id])
        return await TemplateProgressLoader.load(for: plan, activity: activity, model: model, distanceSystem: .metric)
    }

    @Test("a done activity loads the earlier runs of its template, its own marked, and plots the pace faster-is-higher")
    func loadsRuns() async throws {
        let (store, model) = try await makeModel()
        _ = try await addRun(model, store: store, days: 1, watts: 200)
        let plan = try await addRun(model, store: store, days: 3, minutes: 42, speed: 3.2, watts: 210)
        let charts = try #require(try await shown(plan, store: store, model: model)?.charts)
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

    @Test("a graph needs two runs; with one there is a line and no graphs")
    func needsTwo() async throws {
        let (store, model) = try await makeModel()
        let only = try await addRun(model, store: store, days: 1, watts: 200)
        let result = try #require(try await shown(only, store: store, model: model))
        #expect(result.charts == nil)
        #expect(result.hint == "1 earlier run of this workout with similar settings found. The graphs start at 2 runs.")
    }

    @Test("a series without enough runs is left out: power from one run, pace from two")
    func seriesAlone() async throws {
        let (store, model) = try await makeModel()
        _ = try await addRun(model, store: store, days: 1, watts: 200)
        let plan = try await addRun(model, store: store, days: 2)
        let charts = try #require(try await shown(plan, store: store, model: model)?.charts)
        #expect(charts.pace.count == 2)
        #expect(charts.power.isEmpty, "only one run has power")
        #expect(charts.powerSummary == nil)
    }

    @Test("runs of another length are not counted; a workout without a template has nothing to show")
    func otherWorkouts() async throws {
        let (store, model) = try await makeModel()
        _ = try await addRun(model, store: store, days: 1, watts: 200)
        let long = try await addRun(model, store: store, days: 2, minutes: 90, watts: 210)
        let result = try #require(try await shown(long, store: store, model: model))
        #expect(result.charts == nil, "the 90-minute run stands alone")
        #expect(result.hint?.hasPrefix("1 earlier run") == true, "it finds itself only")

        let plain = StructuredWorkout(name: "Plain", sport: .running, blocks: [])
        try await model.add(plain)
        let activity = Activity(source: .manual, sport: .running, start: origin.addingTimeInterval(86_400 * 6), duration: 600)
        try await store.upsert([activity])
        let plainPlan = PlannedActivity(workoutID: plain.id, date: activity.start, completedActivityID: activity.id)
        try await model.add(plainPlan)
        let plainResult = try await shown(plainPlan, store: store, model: model)
        #expect(plainResult == nil, "a workout without a template says nothing")
    }

    @Test("a run with no altitude or power and no others says so; with graphs there is no hint")
    func hints() async throws {
        let (store, model) = try await makeModel()
        let workout = try template.instantiate(values: ["duration": 2700])
        try await model.add(workout)
        let bare = Activity(source: .manual, sport: .running, start: origin.addingTimeInterval(86_400), duration: 600)
        try await store.upsert([bare])
        let plan = PlannedActivity(workoutID: workout.id, date: bare.start, completedActivityID: bare.id)
        try await model.add(plan)
        let none = try #require(try await shown(plan, store: store, model: model))
        #expect(none.charts == nil)
        #expect(none.hint?.contains("altitude or power") == true)
        #expect(none.hint?.contains("20 %") == true)

        _ = try await addRun(model, store: store, days: 2, minutes: 45, watts: 200)
        let plan2 = try await addRun(model, store: store, days: 3, minutes: 45, watts: 210)
        let two = try #require(try await shown(plan2, store: store, model: model))
        #expect(two.charts != nil && two.hint == nil)
    }

    @Test("the activity screen finds the plan through the activity's link, and an unlinked activity has nothing")
    func throughTheLink() async throws {
        let (store, model) = try await makeModel()
        _ = try await addRun(model, store: store, days: 1, watts: 200)
        let plan = try await addRun(model, store: store, days: 2, watts: 210)
        let id = try #require(plan.completedActivityID)
        var activity = try #require(try await store.activities(ids: [id])[id])
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: origin)
        let unlinked = await viewModel.templateProgress(for: activity)
        #expect(unlinked == nil, "no linked plan, no template")
        activity.linkedPlanID = plan.id
        let linked = await viewModel.templateProgress(for: activity)
        #expect(linked?.charts?.power.map(\.value) == [200, 210])
    }

    @Test("a plan outside the loaded window is read from the store")
    func outsideTheWindow() async throws {
        let (store, model) = try await makeModel()
        _ = try await addRun(model, store: store, days: -400, watts: 200)
        let plan = try await addRun(model, store: store, days: -399, watts: 210)
        let id = try #require(plan.completedActivityID)
        var activity = try #require(try await store.activities(ids: [id])[id])
        activity.linkedPlanID = plan.id
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: origin)
        #expect(!model.plans.contains { $0.id == plan.id }, "the plan lies before the loaded range")
        let result = await viewModel.templateProgress(for: activity)
        #expect(result?.charts?.power.map(\.value) == [200, 210])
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
