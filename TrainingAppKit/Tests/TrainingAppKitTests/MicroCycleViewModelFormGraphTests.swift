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

    /// A loaded week view with runs, by default one 60 days back. With the metrics cache, as in the app: a workout before
    /// the loaded days still counts.
    private func makeViewModel(
        runsDaysAgo: [Int] = [60]
    ) async throws -> (MicroCycleViewModel, TrainingModel, FailingActivityStore) {
        let store = InMemoryStore()
        try await store.upsert(runsDaysAgo.map { run(daysAgo: $0) })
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

    @Test("the week view's own load covers the default window (IOS-104)")
    func loadCoversTheWindow() async throws {
        let (viewModel, _, _) = try await makeViewModel()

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
        #expect(!viewModel.formGraph(in: window, asOf: today).coversWindow)

        await viewModel.loadFormGraph(in: window, asOf: today)
        let graph = viewModel.formGraph(in: window, asOf: today)

        #expect(graph.coversWindow)
        #expect(graph.days.count == 11)
        #expect(graph.past.isEmpty)
    }

    @Test("a narrower load afterwards shows as a window that isn't covered, until it is loaded again")
    func narrowerLoad() async throws {
        let (viewModel, model, _) = try await makeViewModel()

        try await model.load(in: day(0)...day(6), asOf: today)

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

    @Test("circles stand on today, on days with an activity and on days with a workout to come")
    func circles() async throws {
        let (viewModel, model, _) = try await makeViewModel(runsDaysAgo: [60, 10])
        let workout = StructuredWorkout(
            id: UUID(), name: "Run", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(3600), target: .heartRateZone(4))])]
        )
        try await model.add(workout, asOf: today)
        // One missed, one to come.
        try await model.add(PlannedActivity(workoutID: workout.id, date: day(-3)), asOf: today)
        try await model.add(PlannedActivity(workoutID: workout.id, date: day(2)), asOf: today)
        await viewModel.loadFormGraph(asOf: today)

        #expect(viewModel.formGraph(asOf: today).markers.map(\.day) == [day(-10), day(0), day(2)])
    }

    @Test("a load that fails leaves the window not covered")
    func failedLoad() async throws {
        let (viewModel, _, activities) = try await makeViewModel()
        await activities.setFailsRangeReads(true)
        let window = day(360)...day(370)

        await viewModel.loadFormGraph(in: window, asOf: today)

        #expect(!viewModel.formGraph(in: window, asOf: today).coversWindow)
    }

    @Test("circles follow races and plans to come, not past ones without an activity, up to the window's ends")
    func circleCases() async throws {
        let (viewModel, model, _) = try await makeViewModel(runsDaysAgo: [60, 35, 10, 2])
        let workout = StructuredWorkout(
            id: UUID(), name: "Run", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(3600), target: .heartRateZone(4))])]
        )
        try await model.add(workout, asOf: today)
        // Today's, one matched to an activity of a day that has its circle anyway, and one on the last day.
        try await model.add(PlannedActivity(workoutID: workout.id, date: day(0)), asOf: today)
        let matched = try #require(model.activities.first { calendar.isDate($0.start, inSameDayAs: day(-2)) })
        try await model.add(
            PlannedActivity(workoutID: workout.id, date: day(-4), completedActivityID: matched.id), asOf: today
        )
        try await model.add(PlannedActivity(workoutID: workout.id, date: day(21)), asOf: today)
        try await model.add(Race(name: "Gone", date: day(-5), priority: .secondary, distanceMeters: 5000), asOf: today)
        try await model.add(Race(name: "Ten", date: day(6), priority: .secondary, distanceMeters: 10_000), asOf: today)
        await viewModel.loadFormGraph(asOf: today)

        #expect(viewModel.formGraph(asOf: today).markers.map(\.day)
            == [day(-35), day(-10), day(-2), day(0), day(6), day(21)])
    }

    @Test("weeks that start on Sunday get their date lines there")
    func sundayWeeks() async throws {
        var athlete = athlete
        athlete.weekStartsOn = .sunday
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, fitnessMetricsCacheStore: store
        )
        let viewModel = MicroCycleViewModel(
            model: TrainingModel(stores: stores, athlete: athlete), refresher: FakeRefresher(), today: today
        )

        let weekStarts = viewModel.formGraph(asOf: today).weekStarts

        #expect(!weekStarts.isEmpty)
        #expect(weekStarts.allSatisfy { calendar.component(.weekday, from: $0) == 1 })
    }

    /// Runs on every one of the thirty days from `daysAgo` days back, for a peak of fitness.
    private func block(daysAgo: Int) -> [Int] {
        Array((daysAgo - 29)...daysAgo)
    }

    @Test("the vertical range reaches the highest fitness of the past half year, beyond the loaded days")
    func peakOfTheYear() async throws {
        let (viewModel, model, _) = try await makeViewModel(runsDaysAgo: block(daysAgo: 150))

        let graph = viewModel.formGraph(asOf: today)

        let peak = try #require(graph.fitnessPeak)
        #expect(peak > (graph.days.map(\.fitness).max() ?? 0) * 2)
        #expect(graph.fitnessDomain.upperBound > peak)
        #expect(!model.metrics.contains { $0.ctl == peak })
    }

    @Test("a peak more than half a year back doesn't count")
    func olderPeak() async throws {
        let (viewModel, _, _) = try await makeViewModel(runsDaysAgo: block(daysAgo: 400))

        let graph = viewModel.formGraph(asOf: today)

        let peak = try #require(graph.fitnessPeak)
        let highestEver = try #require(await viewModel.model.stores.fitnessMetricsCacheStore?
            .cachedMetrics(in: day(-500)...today).map(\.ctl).max())
        #expect(peak < highestEver / 2)
    }

    @Test("the weeks around today share one vertical range")
    func sharedRange() async throws {
        let (viewModel, _, _) = try await makeViewModel(runsDaysAgo: block(daysAgo: 150))

        let peaks = (-1...1).compactMap { offset in
            viewModel.periodDates(offsetPeriods: offset).first.flatMap {
                viewModel.formCard(for: $0, asOf: today).graph.fitnessPeak
            }
        }

        #expect(peaks.count == 3)
        #expect(Set(peaks).count == 1)
    }

    /// A week view with a heavy plan on each of the given days ahead.
    private func makeViewModel(
        plannedDaysAhead: ClosedRange<Int>, load: Double = 300
    ) async throws -> (MicroCycleViewModel, TrainingModel, [PlannedActivity]) {
        let (viewModel, model, _) = try await makeViewModel()
        let workout = StructuredWorkout(name: "Long", sport: .running, blocks: [])
        let plans = plannedDaysAhead.map { PlannedActivity(workoutID: workout.id, date: day($0), expectedLoadOverride: load) }
        try await model.stores.workoutStore.upsert([workout])
        try await model.stores.planStore.upsert(plans)
        await viewModel.load(asOf: today)
        return (viewModel, model, plans)
    }

    @Test("the vertical range counts the half year ahead, the same whichever week around today is shown")
    func peakAheadDoesNotFollowTheLoadedDays() async throws {
        let (viewModel, model, _) = try await makeViewModel(plannedDaysAhead: 1...150)
        let first = try #require(viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today).graph.fitnessPeak)
        // Far more than the weeks loaded reach.
        #expect(first > (model.metrics.map(\.ctl).max() ?? 0) * 1.5)

        var peaks = [first]
        for forward in [true, true, false, false, false, false] {
            if forward { viewModel.goToNextPeriod() } else { viewModel.goToPreviousPeriod() }
            await viewModel.load(asOf: today)
            peaks.append(try #require(viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today).graph.fitnessPeak))
        }

        for peak in peaks { #expect(abs(peak - first) < 0.001) }
    }

    @Test("a plan more than half a year ahead doesn't count")
    func peakBeyondHalfAYearAhead() async throws {
        let (viewModel, _, _) = try await makeViewModel(plannedDaysAhead: 200...300)

        let peak = viewModel.formGraph(asOf: today).fitnessPeak

        let (without, _, _) = try await makeViewModel()
        #expect(peak == without.formGraph(asOf: today).fitnessPeak)
    }

    @Test("the days ahead follow the plan once it changes")
    func peakAheadFollowsThePlan() async throws {
        let (viewModel, model, plans) = try await makeViewModel(plannedDaysAhead: 1...100)
        let before = try #require(viewModel.formGraph(asOf: today).fitnessPeak)
        let key = viewModel.fitnessOutlookKey

        // A plan in the loaded days: what the screen watches for to read the days ahead again.
        try await model.deletePlan(id: plans[0].id, asOf: today)
        #expect(viewModel.fitnessOutlookKey != key)
        for plan in plans.dropFirst() { try await model.deletePlan(id: plan.id, asOf: today) }
        await viewModel.refreshFitnessHistory(asOf: today)

        #expect(try #require(viewModel.formGraph(asOf: today).fitnessPeak) < before / 2)
    }

    @Test("a read that fails keeps the days ahead there were")
    func failedReadKeepsThePeak() async throws {
        let (viewModel, model, plans) = try await makeViewModel(plannedDaysAhead: 1...100)
        let before = try #require(viewModel.formGraph(asOf: today).fitnessPeak)
        let workout = StructuredWorkout(name: "Other", sport: .running, blocks: [])
        try await model.stores.workoutStore.upsert([workout])
        try await model.stores.planStore.upsert([PlannedActivity(workoutID: workout.id, date: day(200), expectedLoadOverride: 900)])
        _ = plans
        let activities = try #require(model.stores.activityStore as? FailingActivityStore)
        await activities.setFailsRangeReads(true)

        await viewModel.refreshFitnessHistory(asOf: today)

        #expect(viewModel.formGraph(asOf: today).fitnessPeak == before)
    }
}
