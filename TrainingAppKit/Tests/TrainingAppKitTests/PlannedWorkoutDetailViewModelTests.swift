import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("PlannedWorkoutDetailViewModel")
struct PlannedWorkoutDetailViewModelTests {
    private func day(_ offset: Int) -> Date {
        Date(timeIntervalSince1970: 1_700_000_000 + Double(offset) * 86400)
    }

    private func makeModel() async throws -> TrainingModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store
        )
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        try await store.save(athlete)
        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(-7)...day(14), asOf: day(0))
        return model
    }

    private func intervalWorkout() -> StructuredWorkout {
        var workout = StructuredWorkout(
            name: "Intervals", sport: .running,
            blocks: [
                WorkoutBlock(steps: [WorkoutStep(kind: .warmup, goal: .time(600), target: .heartRateZone(1))]),
                WorkoutBlock(
                    steps: [
                        WorkoutStep(kind: .work, goal: .time(480), target: .heartRateZone(4)),
                        WorkoutStep(kind: .recovery, goal: .distance(400), target: .heartRateZone(1)),
                    ],
                    repetitions: 4
                ),
                WorkoutBlock(steps: [WorkoutStep(kind: .cooldown, goal: .open)]),
            ]
        )
        workout.workoutKitID = UUID()
        return workout
    }

    @Test("stepCards shows the workout's blocks as step cards, repeats grouped")
    func stepCardsDescribeBlocks() async throws {
        let model = try await makeModel()
        let workout = intervalWorkout()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)

        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil)

        let cards = viewModel.stepCards
        #expect(cards.map(\.repetitions) == [1, 4, 1])
        #expect(cards.map(\.isGroup) == [false, true, false])
        #expect(cards[1].steps.map(\.title) == ["Work", "Recovery"])
        #expect(cards[0].steps[0].detail == "10:00")
        #expect(cards[2].steps[0].end == .open)
    }

    @Test("a duration-based workout shows an estimated distance too, from the athlete's pace model")
    func durationBasedWorkoutShowsProjectedDistance() async throws {
        let model = try await makeModel()
        let workout = intervalWorkout()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)

        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil)

        #expect((viewModel.expectedDuration ?? 0) > 0)
        #expect((viewModel.expectedDistanceMeters ?? 0) > 0)
        #expect(viewModel.isDistanceForecast)
        #expect(viewModel.summary.name == "Intervals")
    }

    @Test("a distance-only workout shows its distance")
    func distanceOnlyWorkoutShowsDistance() async throws {
        let model = try await makeModel()
        let workout = StructuredWorkout(
            name: "Reps", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .distance(400), target: .heartRateZone(4))], repetitions: 5)]
        )
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)

        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil)

        #expect(viewModel.expectedDistanceMeters == 2000)
        // Defined by the workout's own steps, so not a forecast.
        #expect(!viewModel.isDistanceForecast)
    }

    @Test("the Expected grid has duration, distance and load, marks forecasts, and adds the course's ascent (IOS-166)")
    func expectedFiguresMarkForecastsAndAscent() async throws {
        let model = try await makeModel()
        let workout = intervalWorkout()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil)
        let summary = viewModel.summary

        let figures = viewModel.figures(summary: summary, ascentMeters: 123.4, distanceSystem: .metric)
        #expect(figures.map(\.kind) == [.time, .distance, .load, .ascent])
        // An open cool-down and distance recoveries: duration and distance are forecasts, so grey.
        #expect(figures.first { $0.kind == .time }?.isEstimated == true)
        #expect(figures.first { $0.kind == .distance }?.isEstimated == true)
        #expect(figures.first { $0.kind == .ascent }?.value == "123 m")
        #expect(figures.first { $0.kind == .ascent }?.isEstimated == false)

        // No course, or a flat one: no ascent.
        #expect(!viewModel.figures(summary: summary, ascentMeters: nil).contains { $0.kind == .ascent })
        #expect(!viewModel.figures(summary: summary, ascentMeters: 0.4).contains { $0.kind == .ascent })
        #expect(viewModel.footnote(summary)?.hasPrefix("Forecast from your") == true)
    }

    @Test("a workout defined by its own distance steps has no forecast mark on its distance")
    func distanceWorkoutHasNoForecastMarks() async throws {
        let model = try await makeModel()
        let workout = StructuredWorkout(
            name: "Reps", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .distance(400), target: .heartRateZone(4))], repetitions: 5)]
        )
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil)

        let figures = viewModel.figures(summary: viewModel.summary, ascentMeters: nil, distanceSystem: .metric)
        #expect(figures.first { $0.kind == .distance }?.value == WorkoutBlockCard.distanceText(2000, in: .metric))
        #expect(figures.first { $0.kind == .distance }?.isEstimated == false)
    }

    @Test("the header gives the plan the tag a linked activity would get, and its day without a time")
    func headerTagsAndDay() async throws {
        let model = try await makeModel()
        let workout = intervalWorkout()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil)

        #expect(viewModel.tags == [ActivityTag(sessionType: workout.sessionType)])
        #expect(!viewModel.dayText.contains(":"))
        #expect(viewModel.headerSport(viewModel.summary) == viewModel.summary.sport.displayName(venue: viewModel.summary.venue))
    }

    @Test("the Steps card's table unfolds the workout's steps, and is missing without the workout (IOS-167)")
    func stepTable() async throws {
        let model = try await makeModel()
        let workout = intervalWorkout()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)
        let table = try #require(PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil).stepTable(distanceSystem: .metric))
        // Warm-up, 4 × (work, recovery), cool-down.
        #expect(table.compactRows.count == 4)
        #expect(table.rows.count == 10)
        #expect(table.profile != nil)

        let orphan = PlannedActivity(workoutID: UUID(), date: day(4))
        #expect(PlannedWorkoutDetailViewModel(model: model, plan: orphan, scheduler: nil).stepTable() == nil)
    }

    @Test("deletionMessage names the workout and the plan's day in the athlete's timezone")
    func deletionMessageNamesWorkoutAndDay() async throws {
        let model = try await makeModel()
        let workout = intervalWorkout()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)

        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil)

        #expect(viewModel.deletionMessage.hasPrefix("Intervals on "))
    }

    @Test("delete() removes the plan but keeps its workout, and removes its WorkoutKit entry")
    func deleteRemovesPlanKeepsWorkout() async throws {
        let model = try await makeModel()
        let workout = intervalWorkout()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        let other = PlannedActivity(workoutID: workout.id, date: day(4))
        try await model.add(plan)
        try await model.add(other)
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: scheduler)
        #expect(!viewModel.isDeleted)

        let didDelete = await viewModel.delete()

        #expect(didDelete)
        #expect(viewModel.isDeleted)
        #expect(model.plans.map(\.id) == [other.id])
        #expect(model.workouts.map(\.id) == [workout.id])
        #expect(await scheduler.unscheduledPlans.map(\.id) == [plan.id])
        #expect(viewModel.deleteError == nil)
    }

    @Test("delete() works for a plan whose workout left the library, and still removes its Watch entry")
    func deleteOrphanedPlan() async throws {
        let model = try await makeModel()
        let orphan = PlannedActivity(workoutID: UUID(), date: day(3))
        try await model.add(orphan)
        let scheduler = FakeScheduler()
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: orphan, scheduler: scheduler)

        #expect(await viewModel.delete())

        #expect(model.plans.isEmpty)
        #expect(await scheduler.unscheduledPlans.map(\.id) == [orphan.id])
    }

    @Test("delete() and an edit through makeEditor() report a plan change, so the Watch sync runs again")
    func deleteAndEditReportPlanChange() async throws {
        let model = try await makeModel()
        let workout = intervalWorkout()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: FakeScheduler())
        let changes = ChangeCounter()
        viewModel.onPlansChanged = { changes.count += 1 }

        let editor = viewModel.makeEditor()
        editor.loadOverride = 90
        #expect(await editor.save(asOf: day(0)))
        #expect(changes.count == 1)

        #expect(await viewModel.delete())
        #expect(changes.count == 2)
    }

    @Test("the summary follows an edit saved through makeEditor()")
    func summaryFollowsEdit() async throws {
        let model = try await makeModel()
        let workout = intervalWorkout()
        try await model.add(workout)
        let plan = PlannedActivity(workoutID: workout.id, date: day(3))
        try await model.add(plan)
        let viewModel = PlannedWorkoutDetailViewModel(model: model, plan: plan, scheduler: nil)

        let editor = viewModel.makeEditor()
        editor.loadOverride = 90
        #expect(await editor.save())

        #expect(viewModel.plan.expectedLoadOverride == 90)
        #expect(viewModel.summary.load == 90)
    }
}
