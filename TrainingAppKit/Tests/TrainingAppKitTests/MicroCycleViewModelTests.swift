import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("MicroCycleViewModel")
struct MicroCycleViewModelTests {
    private func day(_ offset: Int) -> Date {
        Date(timeIntervalSince1970: 1_700_000_000 + Double(offset) * 86400)
    }

    private func makeStores() -> (InMemoryStore, StoreSet) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store
        )
        return (store, stores)
    }

    private func makeModel(weekStartsOn: Weekday = .monday) -> TrainingModel {
        let (_, stores) = makeStores()
        let athlete = AthleteProfile.fixture(weekStartsOn: weekStartsOn, timeZoneIdentifier: "UTC")
        return TrainingModel(stores: stores, athlete: athlete)
    }

    @Test("displayedPeriodStart lands on the athlete's week-start day, not just any day")
    func displayedPeriodStartRespectsWeekStartsOn() {
        let model = makeModel(weekStartsOn: .monday)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(3))

        let calendar = MicroCycleViewModel.calendar(for: model.athlete)
        #expect(calendar.component(.weekday, from: viewModel.displayedPeriodStart) == Weekday.monday.rawValue)
    }

    @Test("periodDates has exactly the 7 days starting at displayedPeriodStart")
    func periodDatesIsSevenConsecutiveDays() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        #expect(viewModel.periodDates.count == 7)
        #expect(viewModel.periodDates.first == viewModel.displayedPeriodStart)
    }

    @Test("periodDates(offsetPeriods:) returns the neighboring weeks without moving displayedPeriodStart")
    func periodDatesWithOffsetReflectsNeighboringPeriodsOnly() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)
        let originalStart = viewModel.displayedPeriodStart

        let previous = viewModel.periodDates(offsetPeriods: -1)
        let next = viewModel.periodDates(offsetPeriods: 1)

        #expect(previous.count == 7)
        #expect(next.count == 7)
        #expect(previous.first == calendar.date(byAdding: .day, value: -7, to: originalStart))
        #expect(next.first == calendar.date(byAdding: .day, value: 7, to: originalStart))
        // Neither call should have moved the actual navigation state.
        #expect(viewModel.displayedPeriodStart == originalStart)
    }

    @Test("isToday(_:) matches only the calendar day of the given reference date")
    func isTodayMatchesOnlyTheReferenceDay() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)
        let startOfDay2 = calendar.startOfDay(for: day(2))

        #expect(viewModel.isToday(day(2), asOf: day(2)))
        #expect(!viewModel.isToday(day(2), asOf: day(3)))
        #expect(!viewModel.isToday(day(2), asOf: startOfDay2.addingTimeInterval(-1)))
    }

    @Test("isPast(_:) is true only for a calendar day strictly before today's")
    func isPastMatchesOnlyDaysBeforeToday() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        #expect(viewModel.isPast(day(1), asOf: day(2)))
        #expect(!viewModel.isPast(day(2), asOf: day(2)))
        #expect(!viewModel.isPast(day(3), asOf: day(2)))
    }

    @Test("chartRange spans the week before, the displayed week, and the week after")
    func chartRangeIsThreePeriodsCenteredOnDisplayedPeriod() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)

        let expectedStart = calendar.date(byAdding: .day, value: -7, to: viewModel.displayedPeriodStart)!
        let expectedEnd = calendar.date(byAdding: .day, value: 13, to: viewModel.displayedPeriodStart)!

        #expect(viewModel.chartRange.lowerBound == expectedStart)
        #expect(viewModel.chartRange.upperBound == expectedEnd)
        // 3 weeks = 21 days inclusive of both ends.
        let dayCount = calendar.dateComponents([.day], from: expectedStart, to: expectedEnd).day!
        #expect(dayCount == 20)
    }

    @Test("chartRange(for:) matches chartRange for the currently displayed period, and shifts for others")
    func chartRangeForPeriodStartMatchesUnparameterizedForDisplayedPeriod() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)

        #expect(viewModel.chartRange(for: viewModel.displayedPeriodStart) == viewModel.chartRange)

        let nextPeriodStart = calendar.date(byAdding: .day, value: 7, to: viewModel.displayedPeriodStart)!
        let nextRangeStart = calendar.date(byAdding: .day, value: -7, to: nextPeriodStart)!
        let nextRangeEnd = calendar.date(byAdding: .day, value: 13, to: nextPeriodStart)!
        #expect(viewModel.chartRange(for: nextPeriodStart) == nextRangeStart...nextRangeEnd)
    }

    @Test(
        "chartMetrics(for:) scopes to that period's own chartRange, independent of displayedPeriodStart (MVP1-32)"
    )
    func chartMetricsForPeriodStartIsScopedToThatPeriod() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: athlete)

        // Inside the *next* week's own chartRange but outside the currently displayed week's --
        // proves chartMetrics(for:) reads the given week's own window, not displayedPeriodStart's.
        let nextPeriodStart = calendar.date(byAdding: .day, value: 7, to: viewModel.displayedPeriodStart)!
        let dayInNextWeeksRange = calendar.date(byAdding: .day, value: 18, to: viewModel.displayedPeriodStart)!
        let activity = Activity(source: .manual, sport: .running, start: dayInNextWeeksRange, duration: 1800)
        try await store.upsert([activity])

        await viewModel.load(asOf: day(0))

        #expect(viewModel.chartMetrics(for: nextPeriodStart).contains { calendar.isDate($0.day, inSameDayAs: dayInNextWeeksRange) })
        #expect(!viewModel.chartMetrics.contains { calendar.isDate($0.day, inSameDayAs: dayInNextWeeksRange) })
    }

    @Test("displayedPeriodRange(for:) matches displayedPeriodRange for the currently displayed period, and shifts for others")
    func displayedPeriodRangeForPeriodStartMatchesUnparameterizedForDisplayedPeriod() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)

        #expect(viewModel.displayedPeriodRange(for: viewModel.displayedPeriodStart) == viewModel.displayedPeriodRange)

        let nextPeriodStart = calendar.date(byAdding: .day, value: 7, to: viewModel.displayedPeriodStart)!
        let expectedNextRange = nextPeriodStart...calendar.date(byAdding: .day, value: 7, to: nextPeriodStart)!
        #expect(viewModel.displayedPeriodRange(for: nextPeriodStart) == expectedNextRange)
    }

    @Test(
        "load(asOf:) fetches wide enough to cover the displayed week's neighbors' own chartRanges, not just its own (MVP1-32)"
    )
    func loadFetchesWideEnoughForNeighboringPeriodsOwnCharts() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: athlete)

        // Outside the displayed week's own chartRange (whose upper bound is +13 days) but inside
        // the *next* week's chartRange (+7 -7...+7 +13 = 0...+20) -- proves `load` reaches far
        // enough for MicroCycleView's "next" carousel page to render its own complete chart immediately,
        // without waiting for a swipe to trigger a further load.
        let dayInNextWeeksRange = calendar.date(byAdding: .day, value: 18, to: viewModel.displayedPeriodStart)!
        let activity = Activity(source: .manual, sport: .running, start: dayInNextWeeksRange, duration: 1800)
        try await store.upsert([activity])

        await viewModel.load(asOf: day(0))

        #expect(model.activities.map(\.id) == [activity.id])
    }

    @Test("displayedPeriodRange tracks displayedPeriodStart, following navigation rather than staying on today")
    func displayedPeriodRangeFollowsNavigation() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)

        func expectedRange(for periodStart: Date) -> ClosedRange<Date> {
            periodStart...calendar.date(byAdding: .day, value: 7, to: periodStart)!
        }

        // Before navigating, displayedPeriodRange matches the initial displayed week.
        #expect(viewModel.displayedPeriodRange == expectedRange(for: viewModel.displayedPeriodStart))

        // After navigating, displayedPeriodRange should follow displayedPeriodStart, not stay behind.
        viewModel.goToNextPeriod()
        viewModel.goToNextPeriod()
        #expect(viewModel.displayedPeriodRange == expectedRange(for: viewModel.displayedPeriodStart))
    }

    @Test("displayedWeekOfYear matches the calendar's own weekOfYear component for displayedPeriodStart")
    func displayedWeekOfYearMatchesCalendarComponent() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)

        #expect(viewModel.displayedWeekOfYear == calendar.component(.weekOfYear, from: viewModel.displayedPeriodStart))

        viewModel.goToNextPeriod()
        #expect(viewModel.displayedWeekOfYear == calendar.component(.weekOfYear, from: viewModel.displayedPeriodStart))
    }

    @Test("displayedPeriodDateRangeDescription spans displayedPeriodStart through 6 days later, with the year on the end date")
    func displayedPeriodDateRangeDescriptionSpansThePeriod() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)
        let periodEnd = calendar.date(byAdding: .day, value: 6, to: viewModel.displayedPeriodStart)!

        let description = viewModel.displayedPeriodDateRangeDescription

        #expect(description.contains(String(calendar.component(.year, from: periodEnd))))
        #expect(!description.isEmpty)
    }

    /// Dec 26, 2022 (Mon) – Jan 1, 2023 (Sun): only 1 of its 7 days falls in 2023, so ISO-8601
    /// calls this week 52 of 2022, not week 1 of 2023 — Foundation's own Gregorian default
    /// (`minimumDaysInFirstWeek == 1`) would say week 1 of 2023, which is what an athlete's other
    /// tools (and their own expectation) would disagree with.
    private func dateOfDecember28th2022() -> Date {
        var components = DateComponents()
        components.year = 2022
        components.month = 12
        components.day = 28
        components.timeZone = TimeZone(identifier: "UTC")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: components)!
    }

    @Test("displayedWeekOfYear follows ISO-8601 week numbering across a year boundary, not Foundation's Gregorian default")
    func displayedWeekOfYearFollowsISO8601NearYearBoundary() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: dateOfDecember28th2022())

        // The literal expected ISO week number, not the same Calendar computation under test —
        // this is the case that catches a wrong `minimumDaysInFirstWeek`, which a test that only
        // re-derives the expectation from `MicroCycleViewModel.calendar(for:)` itself cannot.
        #expect(viewModel.displayedWeekOfYear == 52)
    }

    @Test("displayedPeriodDateRangeDescription shows both years when the week crosses a year boundary")
    func displayedPeriodDateRangeDescriptionShowsBothYearsAcrossBoundary() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: dateOfDecember28th2022())

        let description = viewModel.displayedPeriodDateRangeDescription

        #expect(description.contains("2022"))
        #expect(description.contains("2023"))
    }

    @Test("goToNextPeriod/goToPreviousPeriod move by exactly 7 days")
    func weekNavigationMovesBySevenDays() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let start = viewModel.displayedPeriodStart
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)

        viewModel.goToNextPeriod()
        #expect(viewModel.displayedPeriodStart == calendar.date(byAdding: .day, value: 7, to: start))

        viewModel.goToPreviousPeriod()
        viewModel.goToPreviousPeriod()
        #expect(viewModel.displayedPeriodStart == calendar.date(byAdding: .day, value: -7, to: start))
    }

    @Test("goToToday returns to the week containing the given date after navigating away")
    func goToTodayReturnsToCurrentPeriod() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let start = viewModel.displayedPeriodStart

        viewModel.goToNextPeriod()
        viewModel.goToNextPeriod()
        #expect(viewModel.displayedPeriodStart != start)

        viewModel.goToToday(asOf: day(0))
        #expect(viewModel.displayedPeriodStart == start)
    }

    @Test("goToPeriod(containing:) jumps to an arbitrary date's week, not just today's")
    func goToPeriodJumpsToArbitraryDate() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)
        // Several weeks away from `today`, so this can't be confused with `goToToday`'s target.
        let target = day(40)
        let expectedStart = calendar.dateInterval(of: .weekOfYear, for: target)!.start

        viewModel.goToPeriod(containing: target)

        #expect(viewModel.displayedPeriodStart == expectedStart)
        #expect(viewModel.displayedPeriodStart != calendar.dateInterval(of: .weekOfYear, for: day(0))!.start)
    }

    @Test("activities(on:) and plans(on:) filter to exactly that calendar day")
    func activitiesAndPlansFilterByDay() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let workout = StructuredWorkout(
            name: "Steady", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(2))])]
        )
        let onDay = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        let otherDay = Activity(source: .manual, sport: .cycling, start: day(3), duration: 1800)
        let plan = PlannedActivity(workoutID: workout.id, date: day(2))
        try await store.upsert([workout])
        try await store.upsert([onDay, otherDay])
        try await store.upsert([plan])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        #expect(viewModel.activities(on: day(2)).map(\.id) == [onDay.id])
        #expect(viewModel.activities(on: day(3)).map(\.id) == [otherDay.id])
        #expect(viewModel.plans(on: day(2)).map(\.id) == [plan.id])
        #expect(viewModel.plans(on: day(3)).isEmpty)
        #expect(viewModel.workout(for: plan)?.id == workout.id)
    }

    @Test("plannedCardSummary shows distance for a distance-only workout, duration otherwise, and falls back when the workout is missing")
    func plannedCardSummaryExtent() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let timed = StructuredWorkout(
            name: "Steady", sport: .cycling,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(2))])]
        )
        let distance = StructuredWorkout(
            name: "Reps", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .distance(400), target: .heartRateZone(4))], repetitions: 5)]
        )
        let timedPlan = PlannedActivity(workoutID: timed.id, date: day(2))
        let distancePlan = PlannedActivity(workoutID: distance.id, date: day(2), expectedLoadOverride: 55)
        let orphanPlan = PlannedActivity(workoutID: UUID(), date: day(2))
        try await store.upsert([timed, distance])
        try await store.upsert([timedPlan, distancePlan, orphanPlan])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        let timedSummary = viewModel.plannedCardSummary(for: timedPlan)
        #expect(timedSummary.sport == .cycling)
        #expect(timedSummary.name == "Steady")
        #expect(timedSummary.extent == .duration(1800))

        let distanceSummary = viewModel.plannedCardSummary(for: distancePlan)
        #expect(distanceSummary.extent == .distance(meters: 2000))
        #expect(distanceSummary.load == 55)

        let orphanSummary = viewModel.plannedCardSummary(for: orphanPlan)
        #expect(orphanSummary.sport == .running)
        #expect(orphanSummary.name == nil)
        #expect(orphanSummary.extent == nil)
    }

    @Test("plannedCardSummary shows duration for mixed/open workouts and for a workout with no steps, never 0 m")
    func plannedCardSummaryMixedOpenAndEmpty() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let mixed = StructuredWorkout(
            name: "Mixed", sport: .running,
            blocks: [WorkoutBlock(steps: [
                WorkoutStep(kind: .work, goal: .distance(1000), target: .heartRateZone(3)),
                WorkoutStep(kind: .work, goal: .time(600), target: .heartRateZone(2)),
            ])]
        )
        let open = StructuredWorkout(
            name: "Open", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .open, target: .heartRateZone(2))])]
        )
        let empty = StructuredWorkout(name: "Empty", sport: .running, blocks: [WorkoutBlock(steps: [])])
        let plans = [mixed, open, empty].map { PlannedActivity(workoutID: $0.id, date: day(2)) }
        try await store.upsert([mixed, open, empty])
        try await store.upsert(plans)

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        for plan in plans {
            guard case .duration = viewModel.plannedCardSummary(for: plan).extent else {
                Issue.record("expected a duration extent for \(String(describing: viewModel.workout(for: plan)?.name))")
                continue
            }
        }
    }

    @Test("pendingPlans(on:) omits plans already matched to a completed activity")
    func pendingPlansOmitsReconciled() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let workout = StructuredWorkout(
            name: "Steady", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(2))])]
        )
        let pending = PlannedActivity(workoutID: workout.id, date: day(2))
        let matched = PlannedActivity(workoutID: workout.id, date: day(2), completedActivityID: UUID())
        try await store.upsert([workout])
        try await store.upsert([pending, matched])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        #expect(viewModel.pendingPlans(on: day(2)).map(\.id) == [pending.id])
        #expect(viewModel.plans(on: day(2)).count == 2)
    }

    @Test("races(on:) returns that day's races, primary first")
    func racesOnDayOrderedByPriority() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let tertiary = Race(name: "Parkrun", date: day(2), priority: .tertiary)
        let primary = Race(name: "Marathon", date: day(2), priority: .primary)
        let other = Race(name: "Elsewhere", date: day(4), priority: .secondary)
        try await store.upsert([tertiary, primary, other])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        #expect(viewModel.races(on: day(2)).map(\.id) == [primary.id, tertiary.id])
        #expect(viewModel.races(on: day(3)).isEmpty)
    }

    @Test("chartRaces(for:) returns the races in that week's chartRange, in date order (MVP2-104)")
    func chartRacesScopedToChartRange() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: athlete)
        let periodStart = viewModel.displayedPeriodStart
        func offset(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: periodStart)! }
        let later = Race(name: "Later", date: offset(10), priority: .secondary)
        let earlier = Race(name: "Earlier", date: offset(2), priority: .primary)
        let outside = Race(name: "Outside", date: offset(40), priority: .tertiary)
        try await store.upsert([later, earlier, outside])

        await viewModel.load(asOf: day(0))

        #expect(viewModel.chartRaces(for: periodStart).map(\.id) == [earlier.id, later.id])
    }

    @Test("chartRaces(for:) keeps only the most important race of a day (MVP2-104)")
    func chartRacesOnePerDay() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: athlete)
        let periodStart = viewModel.displayedPeriodStart
        let raceDay = calendar.date(byAdding: .day, value: 3, to: periodStart)!
        let tertiary = Race(name: "Parkrun", date: raceDay, priority: .tertiary)
        let primary = Race(name: "Marathon", date: raceDay, priority: .primary)
        let boundary = Race(name: "Last day", date: viewModel.chartRange(for: periodStart).upperBound, priority: .secondary)
        try await store.upsert([tertiary, primary, boundary])

        await viewModel.load(asOf: day(0))

        #expect(viewModel.chartRaces(for: periodStart).map(\.id) == [primary.id, boundary.id])
    }

    @Test("chartRaces(in:) covers any loaded range, so the detail charts can ask for a year (MVP2-135)")
    func chartRacesInArbitraryRange() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let far = Race(name: "Far", date: day(150), priority: .secondary)
        let near = Race(name: "Near", date: day(2), priority: .tertiary)
        try await store.upsert([far, near])
        let range = day(-10)...day(200)

        _ = await viewModel.metrics(in: range, asOf: day(0))

        #expect(viewModel.chartRaces(in: range).map(\.id) == [near.id, far.id])
        #expect(viewModel.chartRaces(in: day(100)...day(200)).map(\.id) == [far.id])
    }

    @Test("chartBuffer(in:) returns metrics, load split and races for one range, loading it first (MVP2-137)")
    func chartBufferLoadsBeforeReadingRaces() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let race = Race(name: "Far", date: day(150), priority: .primary)
        let activity = Activity(source: .manual, sport: .running, start: day(149), duration: 1800, perceivedExertion: 6)
        try await store.upsert([race])
        try await store.upsert([activity])
        let range = day(100)...day(200)

        // Nothing has loaded this range yet: the buffer itself has to.
        let buffer = await viewModel.chartBuffer(in: range, asOf: day(0))

        #expect(buffer.races.map(\.id) == [race.id])
        #expect(buffer.metrics.allSatisfy { range.contains($0.day) })
        #expect(!buffer.metrics.isEmpty)
        #expect(buffer.dailyLoadSplit.actual.contains { $0.load > 0 })
    }

    @Test("chartBuffer(in:) loads its range once, not once per part (MVP2-138)")
    func chartBufferLoadsOnce() async throws {
        let store = InMemoryStore()
        let racesCounter = CountingRaceStore(base: store)
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: racesCounter, athleteStore: store
        )
        let model = TrainingModel(stores: stores, athlete: AthleteProfile.fixture(timeZoneIdentifier: "UTC"))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        await viewModel.load(asOf: day(0))
        let before = await racesCounter.reads

        _ = await viewModel.chartBuffer(in: day(100)...day(200), asOf: day(0))

        // One `TrainingModel.load(in:)`. It reads the races once, which is what this counts; if
        // TrainingKit's `load` ever reads them twice, expect 2 here for a single load.
        #expect(await racesCounter.reads - before == 1)
    }

    @Test("races on one day with the same priority are ordered by name")
    func racesWithSamePriorityOrderedByName() async throws {
        let (store, stores) = makeStores()
        try await store.upsert([
            Race(name: "Zandvoort 10K", date: day(2), priority: .secondary),
            Race(name: "Amsterdam 10K", date: day(2), priority: .secondary)
        ])
        let model = TrainingModel(stores: stores, athlete: .fixture(timeZoneIdentifier: "UTC"))
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        #expect(viewModel.races(on: day(2)).map(\.name) == ["Amsterdam 10K", "Zandvoort 10K"])
    }

    @Test("a race belongs to the athlete's local day, not the UTC day")
    func racesUseTheAthletesTimeZone() async throws {
        let (store, stores) = makeStores()
        // 2023-11-14 23:30 UTC, which is 12:30 on 15 November in Auckland (UTC+13).
        let raceDate = Date(timeIntervalSince1970: 1_699_920_000 + 23.5 * 3600)
        try await store.upsert([Race(name: "Night Race", date: raceDate, priority: .primary)])
        let model = TrainingModel(stores: stores, athlete: .fixture(timeZoneIdentifier: "Pacific/Auckland"))
        try await model.load(in: raceDate.addingTimeInterval(-3 * 86400)...raceDate.addingTimeInterval(3 * 86400), asOf: raceDate)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: raceDate)
        var auckland = Calendar(identifier: .gregorian)
        auckland.timeZone = TimeZone(identifier: "Pacific/Auckland")!
        let fifteenth = auckland.startOfDay(for: raceDate)

        #expect(viewModel.races(on: fifteenth).map(\.name) == ["Night Race"])
        #expect(viewModel.races(on: auckland.date(byAdding: .day, value: -1, to: fifteenth)!).isEmpty)
    }

    @Test("a race saved after the week loaded shows on its day without reloading")
    func racesIncludeARaceSavedAfterLoad() async throws {
        let (_, stores) = makeStores()
        let model = TrainingModel(stores: stores, athlete: .fixture(timeZoneIdentifier: "UTC"))
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        #expect(viewModel.races(on: day(3)).isEmpty)

        let sheet = RaceSheetViewModel(model: model, date: day(3))
        sheet.name = "Local 10K"
        #expect(await sheet.save())

        #expect(viewModel.races(on: day(3)).map(\.name) == ["Local 10K"])
    }

    @Test("metrics(on:) returns the matching day's fitness metrics, nil outside the loaded range")
    func metricsOnDayFiltersToThatCalendarDay() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let activity = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        try await store.upsert([activity])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        let calendar = MicroCycleViewModel.calendar(for: athlete)
        let metricsOnDay2 = try #require(viewModel.metrics(on: day(2)))
        #expect(calendar.isDate(metricsOnDay2.day, inSameDayAs: day(2)))
        #expect(viewModel.metrics(on: day(100)) == nil)
    }

    @Test("trainingLoad(for:) computes a value when a calculator can score the activity, nil otherwise")
    func trainingLoadReflectsWhetherACalculatorSucceeds() throws {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        // No heart-rate samples and no perceivedExertion: neither calculator can score it.
        let unscored = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        #expect(viewModel.trainingLoad(for: unscored) == nil)

        // perceivedExertion alone is enough for DurationRPECalculator to succeed.
        let scored = Activity(
            source: .manual, sport: .running, start: day(2), duration: 1800, perceivedExertion: 6
        )
        let loaded = try #require(viewModel.trainingLoad(for: scored))
        #expect(loaded == 180.0)
    }

    @Test(
        "overlapWarning(for:) surfaces a real overlap issue, but not a possibleMultisport pairing (MVP1-63)"
    )
    func overlapWarningSkipsPossibleMultisportButSurfacesRealIssues() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")

        // Same time span, same sport, differing data (only `a` has heart-rate samples) -> .merge.
        let a = Activity(
            source: .manual, sport: .running, start: day(2), duration: 1800,
            heartRate: [HeartRateSample(time: day(2), bpm: 140)]
        )
        let b = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        // Fully contained within `a`, different sport -> .possibleMultisport, not a warning.
        let leg = Activity(source: .manual, sport: .cycling, start: day(2).addingTimeInterval(60), duration: 60)
        // No overlap with anything.
        let unrelated = Activity(source: .manual, sport: .swimming, start: day(4), duration: 1800)
        try await store.upsert([a, b, leg, unrelated])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        #expect(viewModel.overlapWarning(for: a) == .merge)
        #expect(viewModel.overlapWarning(for: b) == .merge)
        #expect(viewModel.overlapWarning(for: leg) == nil)
        #expect(viewModel.overlapWarning(for: unrelated) == nil)
    }

    @Test(
        "overlapContext(for:) names the specific other activity, including a possibleMultisport pairing (MVP1-63)"
    )
    func overlapContextNamesTheOtherActivity() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")

        let a = Activity(
            source: .manual, sport: .running, start: day(2), duration: 1800,
            heartRate: [HeartRateSample(time: day(2), bpm: 140)]
        )
        let b = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        let contained = Activity(source: .manual, sport: .swimming, start: day(3), duration: 3600)
        let leg = Activity(source: .manual, sport: .cycling, start: day(3).addingTimeInterval(60), duration: 60)
        try await store.upsert([a, b, contained, leg])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        let mergeContext = try #require(viewModel.overlapContext(for: a))
        #expect(mergeContext.recommendation == .merge)
        #expect(mergeContext.otherActivity.id == b.id)

        // Unlike overlapWarning(for:), this surfaces possibleMultisport too (MVP1-29: the detail
        // sheet is where all four recommendation types should appear distinctly).
        let multisportContext = try #require(viewModel.overlapContext(for: leg))
        #expect(multisportContext.recommendation == .possibleMultisport)
        #expect(multisportContext.otherActivity.id == contained.id)

        let unrelated = Activity(source: .manual, sport: .rowing, start: day(5), duration: 1800)
        try await store.upsert([unrelated])
        try await model.load(in: day(0)...day(6), asOf: day(2))
        #expect(viewModel.overlapContext(for: unrelated) == nil)
    }

    @Test("overlapReviewItems lists every non-multisport-flagged activity once, sorted by start (MVP1-63)")
    func overlapReviewItemsListsAndSorts() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")

        // A slight start offset (still within sameSessionTolerance) so `a`/`b` sort deterministically.
        let a = Activity(
            source: .manual, sport: .running, start: day(3), duration: 1800,
            heartRate: [HeartRateSample(time: day(3), bpm: 140)]
        )
        let b = Activity(
            source: .manual, sport: .running, start: day(3).addingTimeInterval(10), duration: 1800
        )
        // A possibleMultisport pairing -- excluded from the review list.
        let contained = Activity(source: .manual, sport: .swimming, start: day(2), duration: 3600)
        let leg = Activity(source: .manual, sport: .cycling, start: day(2).addingTimeInterval(60), duration: 60)
        try await store.upsert([a, b, contained, leg])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        #expect(viewModel.overlapReviewItems.map(\.activity.id) == [a.id, b.id])
        #expect(viewModel.overlapReviewItems.map(\.recommendation) == [.merge, .merge])
    }

    @Test("resolveOverlap(deleting:) removes the activity from the store and from activities(on:) (MVP1-63)")
    func resolveOverlapDeletesActivity() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let a = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        let b = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        try await store.upsert([a, b])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        #expect(viewModel.activities(on: day(2)).count == 2)

        await viewModel.resolveOverlap(deleting: b.id, asOf: day(2))

        #expect(viewModel.activities(on: day(2)).map(\.id) == [a.id])
        #expect(try await store.activity(id: b.id) == nil)
    }

    @Test("deleteActivity(_:asOf:) removes an activity unconditionally, not just an overlap side (MVP1-65)")
    func deleteActivityRemovesAnyActivity() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        // No overlap involved at all -- proves this isn't limited to resolveOverlap's use case.
        let solo = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        try await store.upsert([solo])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(6), asOf: day(2))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        #expect(viewModel.activities(on: day(2)).map(\.id) == [solo.id])

        await viewModel.deleteActivity(solo, asOf: day(2))

        #expect(viewModel.activities(on: day(2)).isEmpty)
        #expect(try await store.activity(id: solo.id) == nil)
    }

    @Test("overlapWarningCount is live: reflects model.overlapAdvice right away, and updates once an overlap is resolved (MVP1-67)")
    func overlapWarningCountIsLive() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let a = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        let b = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        // A possibleMultisport pairing -- doesn't count toward the total.
        let contained = Activity(source: .manual, sport: .swimming, start: day(3), duration: 3600)
        let leg = Activity(source: .manual, sport: .cycling, start: day(3).addingTimeInterval(60), duration: 60)
        try await store.upsert([a, b, contained, leg])

        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        await viewModel.load(asOf: day(0))

        // No separate "import finished" step needed -- unlike the old `overlapImportSummary`
        // snapshot, the count reflects `model.overlapAdvice` the moment the data is loaded.
        #expect(viewModel.overlapWarningCount == 2)

        // ...and stays live across an unrelated refresh (proving it isn't a one-time snapshot
        // `refresh(asOf:)` alone populates).
        await viewModel.refresh(asOf: day(0))
        #expect(viewModel.overlapWarningCount == 2)

        // Resolving one side of the overlap updates the live count immediately, with no separate
        // refresh step -- the bug MVP1-67 fixes: the old `overlapImportSummary` snapshot stayed
        // frozen at 2 here even after this delete.
        await viewModel.resolveOverlap(deleting: a.id, asOf: day(0))
        #expect(viewModel.overlapWarningCount == 0)
    }

    @Test("connectHealthData(asOf:) and resyncActivities(asOf:) also surface a live overlapWarningCount (MVP1-67)")
    func connectHealthDataAndResyncSurfaceLiveOverlapWarningCount() async throws {
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let a = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        let b = Activity(source: .manual, sport: .running, start: day(2), duration: 1800)
        let importer = OverlapProducingImporter(activities: [a, b])

        let (_, connectStores) = makeStores()
        let connectModel = TrainingModel(stores: connectStores, athlete: athlete)
        let connectRefresher = ModelBackedFakeRefresher(model: connectModel, importer: importer)
        let connectViewModel = MicroCycleViewModel(model: connectModel, refresher: connectRefresher, today: day(0))
        await connectViewModel.load(asOf: day(0))
        #expect(connectViewModel.overlapWarningCount == 0)
        await connectViewModel.connectHealthData(asOf: day(0))
        #expect(connectViewModel.overlapWarningCount == 2)

        let (_, resyncStores) = makeStores()
        let resyncModel = TrainingModel(stores: resyncStores, athlete: athlete)
        let resyncRefresher = ModelBackedFakeRefresher(model: resyncModel, importer: importer)
        let resyncViewModel = MicroCycleViewModel(model: resyncModel, refresher: resyncRefresher, today: day(0))
        await resyncViewModel.load(asOf: day(0))
        #expect(resyncViewModel.overlapWarningCount == 0)
        await resyncViewModel.resyncActivities(asOf: day(0))
        #expect(resyncViewModel.overlapWarningCount == 2)
    }

    @Test("the form card totals are cached per period")
    func formCardTotalsFollowThePeriod() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        let thisPeriodActivity = Activity(
            source: .manual, sport: athlete.mainSport, start: viewModel.displayedPeriodStart,
            duration: 1800, distanceMeters: 5000
        )
        try await store.upsert([thisPeriodActivity])
        await viewModel.load(asOf: day(0))

        let first = viewModel.formCardTotals(for: viewModel.displayedPeriodStart, asOf: day(0))
        #expect(first.distance.done == 5000)

        // Same view model instance, same `today` -- only `displayedPeriodStart` changes. A cache
        // keyed on the wrong thing (e.g. just `today`, or nothing at all) would incorrectly keep
        // returning the first week's 5000m here instead of the next (empty) week's 0m.
        viewModel.goToNextPeriod()
        let next = viewModel.formCardTotals(for: viewModel.displayedPeriodStart, asOf: day(0))

        #expect(next.distance.done == 0)
    }

    @Test("heartRateHistogram(for:) has no bins and no zone boundaries when there's no activity or zone settings")
    func heartRateHistogramEmptyWithNoActivities() async throws {
        let (_, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        await viewModel.refreshPeriodCachesIfNeeded()

        let histogram = await viewModel.heartRateHistogram(for: viewModel.displayedPeriodStart)
        #expect(histogram.bins.isEmpty)
        #expect(histogram.zoneBoundariesBPM == nil)
    }

    @Test("heartRateHistogram(for:) bins an activity's heart-rate samples by bpm, with zone boundaries in bpm")
    func heartRateHistogramBinsActivitySamples() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(
            timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190
        )
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        let activityDay = viewModel.displayedPeriodStart
        // 30s apart (well under the 60s gap threshold), so the whole 10 minutes forms one
        // continuous segment instead of being excluded as a pause -- same fixture pattern
        // `ActivityDetailViewModelTests` uses for a heart-rate-scored activity. A constant 175bpm
        // keeps every segment's average bpm in the same 5-wide bin, so the total lands in one bin.
        let samples = stride(from: 0, through: 600, by: 30).map {
            HeartRateSample(time: activityDay.addingTimeInterval(TimeInterval($0)), bpm: 175)
        }
        let activity = Activity(
            source: .manual, sport: .running, start: activityDay, duration: 600, heartRate: samples
        )
        try await store.upsert([activity])
        await viewModel.load(asOf: day(0))

        let histogram = await viewModel.heartRateHistogram(for: viewModel.displayedPeriodStart)

        let bin = try #require(histogram.bins.first { $0.bpm == 175 })
        #expect(bin.seconds == 600)
        #expect(histogram.bins.reduce(0) { $0 + $1.seconds } == 600)
        #expect(histogram.zoneBoundariesBPM?.count == 6)
    }

    @Test("heartRateHistogram(for:) follows the period asked for")
    func heartRateHistogramRecomputesAfterPeriodNavigation() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(
            timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190
        )
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        let activityDay = viewModel.displayedPeriodStart
        let samples = stride(from: 0, through: 600, by: 30).map {
            HeartRateSample(time: activityDay.addingTimeInterval(TimeInterval($0)), bpm: 175)
        }
        let activity = Activity(
            source: .manual, sport: .running, start: activityDay, duration: 600, heartRate: samples
        )
        try await store.upsert([activity])
        await viewModel.load(asOf: day(0))

        let firstPeriodTotal = await viewModel.heartRateHistogram(for: viewModel.displayedPeriodStart)
            .bins.reduce(0) { $0 + $1.seconds }
        #expect(firstPeriodTotal > 0)

        // Same view model instance -- only `displayedPeriodStart` changes.
        viewModel.goToNextPeriod()
        await viewModel.refreshPeriodCachesIfNeeded()
        let nextPeriodTotal = await viewModel.heartRateHistogram(for: viewModel.displayedPeriodStart)
            .bins.reduce(0) { $0 + $1.seconds }

        #expect(nextPeriodTotal == 0)
    }

    @Test("heartRateHistogram(for:) follows an import into the same period")
    func heartRateHistogramRecomputesAfterActivityCountChanges() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(
            timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190
        )
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        let periodStart = viewModel.displayedPeriodStart
        let firstActivity = Activity(
            source: .manual, sport: .running, start: periodStart, duration: 600,
            heartRate: stride(from: 0, through: 600, by: 30).map {
                HeartRateSample(time: periodStart.addingTimeInterval(TimeInterval($0)), bpm: 175)
            }
        )
        try await store.upsert([firstActivity])
        await viewModel.load(asOf: day(0))

        let firstTotal = await viewModel.heartRateHistogram(for: periodStart).bins.reduce(0) { $0 + $1.seconds }
        #expect(firstTotal == 600)

        // Same displayed week, no navigation -- an import, as from a pull-to-refresh.
        let secondActivity = Activity(
            source: .manual, sport: .running, start: periodStart.addingTimeInterval(3600), duration: 600,
            heartRate: stride(from: 0, through: 600, by: 30).map {
                HeartRateSample(time: periodStart.addingTimeInterval(3600 + TimeInterval($0)), bpm: 140)
            }
        )
        try await store.upsert([secondActivity])
        await viewModel.load(asOf: day(0))

        let secondTotal = await viewModel.heartRateHistogram(for: periodStart).bins.reduce(0) { $0 + $1.seconds }
        #expect(secondTotal == 1200)
    }

    @Test("activityDetailViewModel(for:) wires the model's athlete through")
    func activityDetailViewModelUsesModelAthlete() {
        let (_, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "Europe/Amsterdam")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let activity = Activity(source: .manual, sport: .running, start: day(0), duration: 1800)

        let detail = viewModel.activityDetailViewModel(for: activity)

        #expect(detail.activity.id == activity.id)
        #expect(detail.timeZone.identifier == "Europe/Amsterdam")
    }

    @Test("athleteViewModel wires the model's athlete through")
    func athleteViewModelUsesModelAthlete() {
        let (_, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "Europe/Amsterdam")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        #expect(viewModel.athleteViewModel.athlete.timeZone.identifier == "Europe/Amsterdam")
    }

    @Test("metrics(in:asOf:) returns metrics restricted to the requested range, even far outside the default window")
    func metricsInRangeFiltersToThatRange() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: athlete)

        let farPastDay = calendar.date(byAdding: .day, value: -200, to: viewModel.displayedPeriodStart)!
        // `perceivedExertion` so `DailyLoadSeries` can actually score this activity -- an
        // unscorable one (no heart rate, no RPE) contributes no day to the series at all, which
        // would make this test pass or fail for the wrong reason entirely.
        let activity = Activity(
            source: .manual, sport: .running, start: farPastDay, duration: 1800, perceivedExertion: 5
        )
        try await store.upsert([activity])

        let rangeStart = calendar.date(byAdding: .day, value: -210, to: viewModel.displayedPeriodStart)!
        let metrics = await viewModel.metrics(in: rangeStart...viewModel.displayedPeriodStart, asOf: day(0))

        #expect(metrics.contains { calendar.isDate($0.day, inSameDayAs: farPastDay) })
    }

    @Test("metrics(in:asOf:) doesn't drop data the currently displayed week still needs")
    func metricsInRangeDoesNotClobberCurrentPeriod() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: athlete)

        let currentPeriodActivity = Activity(
            source: .manual, sport: .running, start: viewModel.displayedPeriodStart, duration: 1800
        )
        try await store.upsert([currentPeriodActivity])
        await viewModel.load(asOf: day(0))
        #expect(viewModel.activities(on: viewModel.displayedPeriodStart).map(\.id) == [currentPeriodActivity.id])

        // A far-past, unrelated range -- TrainingModel.load(in:) replaces activities/plans/metrics
        // outright, so this must be unioned with the already-loaded window rather than requested
        // on its own, or the current week's own activity would disappear from the model.
        let farPastStart = calendar.date(byAdding: .day, value: -400, to: viewModel.displayedPeriodStart)!
        let farPastEnd = calendar.date(byAdding: .day, value: -370, to: viewModel.displayedPeriodStart)!
        _ = await viewModel.metrics(in: farPastStart...farPastEnd, asOf: day(0))

        #expect(viewModel.activities(on: viewModel.displayedPeriodStart).map(\.id) == [currentPeriodActivity.id])
    }

    @Test("dailyLoadSplit(in:asOf:) returns the actual/planned split restricted to the requested range, even far outside the default window (MVP2-31)")
    func dailyLoadSplitInRangeFiltersToThatRange() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: athlete)

        let farPastDay = calendar.date(byAdding: .day, value: -200, to: viewModel.displayedPeriodStart)!
        let activity = Activity(
            source: .manual, sport: .running, start: farPastDay, duration: 1800, perceivedExertion: 5
        )
        try await store.upsert([activity])

        let rangeStart = calendar.date(byAdding: .day, value: -210, to: viewModel.displayedPeriodStart)!
        let split = await viewModel.dailyLoadSplit(in: rangeStart...viewModel.displayedPeriodStart, asOf: day(0))

        #expect(split.actual.contains { calendar.isDate($0.day, inSameDayAs: farPastDay) })
    }

    @Test("dailyLoadSplit(in:asOf:) doesn't drop data the currently displayed week still needs (MVP2-31)")
    func dailyLoadSplitInRangeDoesNotClobberCurrentPeriod() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        let calendar = MicroCycleViewModel.calendar(for: athlete)

        let currentPeriodActivity = Activity(
            source: .manual, sport: .running, start: viewModel.displayedPeriodStart, duration: 1800, perceivedExertion: 5
        )
        try await store.upsert([currentPeriodActivity])
        await viewModel.load(asOf: day(0))
        #expect(viewModel.activities(on: viewModel.displayedPeriodStart).map(\.id) == [currentPeriodActivity.id])

        let farPastStart = calendar.date(byAdding: .day, value: -400, to: viewModel.displayedPeriodStart)!
        let farPastEnd = calendar.date(byAdding: .day, value: -370, to: viewModel.displayedPeriodStart)!
        _ = await viewModel.dailyLoadSplit(in: farPastStart...farPastEnd, asOf: day(0))

        #expect(viewModel.activities(on: viewModel.displayedPeriodStart).map(\.id) == [currentPeriodActivity.id])
    }

    @Test("load(asOf:) loads chartRange (3 weeks), not just the displayed week")
    func loadFetchesChartRangeIntoModel() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        // Inside chartRange (the week after the displayed one) but outside periodDates — proves
        // `load` fetches the wider 3-week window, not just the 7 displayed days.
        let calendar = MicroCycleViewModel.calendar(for: athlete)
        let nextPeriodDay = calendar.date(byAdding: .day, value: 10, to: viewModel.displayedPeriodStart)!
        let activity = Activity(source: .manual, sport: .running, start: nextPeriodDay, duration: 1800)
        try await store.upsert([activity])
        #expect(model.activities.isEmpty)

        await viewModel.load(asOf: day(0))

        #expect(model.activities.map(\.id) == [activity.id])
    }

    @Test("hasNoActivities reflects whether an import has ever happened, for the empty-state prompt")
    func hasNoActivitiesReflectsModelState() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        #expect(viewModel.hasNoActivities)

        try await store.saveImportAnchor(ImportAnchor(data: Data([1])))
        try await model.load(in: day(0)...day(6), asOf: day(0))

        #expect(!viewModel.hasNoActivities)
    }

    @Test("the empty state gives way to the calendar once a plan is loaded, and returns when it is gone (MVP2-108)")
    func emptyStateGivesWayToPlans() async throws {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        await viewModel.load(asOf: day(0))
        #expect(viewModel.showsEmptyState)

        let workout = StructuredWorkout(
            name: "Easy", sport: .running, blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800))])]
        )
        try await model.add(workout, asOf: day(0))
        let plan = PlannedActivity(workoutID: workout.id, date: day(2))
        try await model.add(plan, asOf: day(0))

        #expect(!viewModel.showsEmptyState)
        // Still about Health alone: the More tab keeps offering "Connect Apple Health".
        #expect(viewModel.hasNoActivities)

        try await model.deletePlan(id: plan.id, asOf: day(0))

        #expect(viewModel.showsEmptyState)
    }

    @Test("a plan on a past day inside the loaded weeks counts too (MVP2-108)")
    func emptyStateCountsPastPlans() async throws {
        let (store, stores) = makeStores()
        let workout = StructuredWorkout(
            name: "Easy", sport: .running, blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800))])]
        )
        try await store.upsert([workout])
        try await store.upsert([PlannedActivity(workoutID: workout.id, date: day(-3))])
        let model = TrainingModel(stores: stores, athlete: .fixture(timeZoneIdentifier: "UTC"))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        await viewModel.load(asOf: day(0))

        #expect(model.plans.count == 1)
        #expect(!viewModel.showsEmptyState)
    }

    @Test("a plan outside the loaded weeks doesn't count, so the empty state stays")
    func emptyStateIgnoresUnloadedPlans() async throws {
        let (store, stores) = makeStores()
        let workout = StructuredWorkout(
            name: "Easy", sport: .running, blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800))])]
        )
        try await store.upsert([workout])
        try await store.upsert([PlannedActivity(workoutID: workout.id, date: day(200))])
        let model = TrainingModel(stores: stores, athlete: .fixture(timeZoneIdentifier: "UTC"))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        await viewModel.load(asOf: day(0))
        #expect(model.plans.isEmpty)
        #expect(viewModel.showsEmptyState)
    }

    @Test("hasNoActivities stays false once imported, even if the current chart range has no activities")
    func hasNoActivitiesIgnoresCurrentlyLoadedRange() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        // An activity months outside the loaded chart range -- proves hasNoActivities doesn't
        // flip back on just because the displayed week's window happens to be empty.
        let outOfRange = Activity(source: .healthKit(UUID()), sport: .running, start: day(200), duration: 1800)
        try await store.upsert([outOfRange])
        try await store.saveImportAnchor(ImportAnchor(data: Data([1])))

        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        await viewModel.load(asOf: day(0))

        #expect(model.activities.isEmpty)
        #expect(!viewModel.hasNoActivities)
    }

    @Test("refresh(asOf:) toggles isRefreshing and delegates to the refresher")
    func refreshDelegatesAndTogglesFlag() async {
        let model = makeModel()
        let refresher = FakeRefresher()
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, today: day(0))

        #expect(!viewModel.isRefreshing)
        await viewModel.refresh(asOf: day(0))
        #expect(!viewModel.isRefreshing)
        #expect(refresher.callCount == 1)
    }

    @Test("refresh(asOf:) clears isRefreshing even when the refresher throws")
    func refreshClearsFlagOnFailure() async {
        let model = makeModel()
        let refresher = FakeRefresher(shouldThrow: true)
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, today: day(0))

        await viewModel.refresh(asOf: day(0))
        #expect(!viewModel.isRefreshing)
    }

    @Test("resyncActivities(asOf:) toggles isResyncing and delegates to the refresher")
    func resyncDelegatesAndTogglesFlag() async {
        let model = makeModel()
        let refresher = FakeRefresher()
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, today: day(0))

        #expect(!viewModel.isResyncing)
        await viewModel.resyncActivities(asOf: day(0))
        #expect(!viewModel.isResyncing)
        #expect(refresher.resyncCallCount == 1)
    }

    @Test("resyncActivities(asOf:) clears isResyncing even when the refresher throws")
    func resyncClearsFlagOnFailure() async {
        let model = makeModel()
        let refresher = FakeRefresher(shouldThrow: true)
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, today: day(0))

        await viewModel.resyncActivities(asOf: day(0))
        #expect(!viewModel.isResyncing)
    }

    @Test("resyncActivities(asOf:) doesn't affect isRefreshing, and vice versa")
    func resyncAndRefreshFlagsAreIndependent() async {
        let model = makeModel()
        let refresher = FakeRefresher()
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, today: day(0))

        await viewModel.resyncActivities(asOf: day(0))
        #expect(!viewModel.isRefreshing)

        await viewModel.refresh(asOf: day(0))
        #expect(!viewModel.isResyncing)
    }

    @Test("deduplicateActivities(asOf:) toggles isDeduplicating, independent of isRefreshing/isResyncing")
    func deduplicateTogglesFlagIndependently() async {
        let model = makeModel()
        let refresher = FakeRefresher()
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, today: day(0))

        #expect(!viewModel.isDeduplicating)
        await viewModel.deduplicateActivities(asOf: day(0))
        #expect(!viewModel.isDeduplicating)
        #expect(!viewModel.isRefreshing)
        #expect(!viewModel.isResyncing)
    }

    @Test("deduplicateActivities(asOf:) reaches TrainingModel end-to-end")
    func deduplicateActivitiesUpdatesModelEndToEnd() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture()
        let activity = Activity(source: .healthKit(UUID()), sport: .running, start: day(0), duration: 1800)
        try await store.upsert([activity])

        let model = TrainingModel(stores: stores, athlete: athlete)
        try await model.load(in: day(0)...day(0), asOf: day(0))
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        // InMemoryStore's own upsert already prevents real duplicates from existing (see
        // TrainingKit's own InMemoryStoreTests/SwiftDataStoreTests for that store-level
        // behavior), so this can't assert a removal here -- what it proves is that the call
        // genuinely reaches the real TrainingModel/store round trip (not a stub) and leaves a
        // legitimate, non-duplicate activity untouched, without crashing.
        await viewModel.deduplicateActivities(asOf: day(0))

        #expect(model.activities.map(\.id) == [activity.id])
    }

    @Test("resyncActivities(asOf:) reaches TrainingModel end-to-end, same as refresh(asOf:) does")
    func resyncActivitiesUpdatesModelEndToEnd() async throws {
        let model = makeModel()
        let refresher = ModelBackedFakeRefresher(model: model)
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, today: day(0))
        #expect(viewModel.hasNoActivities)

        await viewModel.resyncActivities(asOf: day(0))

        #expect(!viewModel.hasNoActivities)
    }

    @Test("connectHealthData(asOf:) requests authorization before refreshing")
    func connectHealthDataRequestsAuthorizationThenRefreshes() async {
        let model = makeModel()
        let refresher = FakeRefresher()
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, today: day(0))

        await viewModel.connectHealthData(asOf: day(0))

        #expect(refresher.authorizationRequested)
        #expect(refresher.callCount == 1)
        #expect(!viewModel.isRefreshing)
    }

    @Test("connectHealthData(asOf:) skips the import if authorization fails")
    func connectHealthDataSkipsRefreshOnAuthorizationFailure() async {
        let model = makeModel()
        let refresher = FakeRefresher(shouldThrow: true)
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, today: day(0))

        await viewModel.connectHealthData(asOf: day(0))

        #expect(refresher.authorizationRequested)
        #expect(refresher.callCount == 0)
        #expect(!viewModel.isRefreshing)
    }

    @Test("connectHealthData(asOf:) clears hasNoActivities once the import completes")
    func connectHealthDataClearsEmptyState() async throws {
        let model = makeModel()
        let refresher = ModelBackedFakeRefresher(model: model)
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, today: day(0))
        #expect(viewModel.hasNoActivities)

        await viewModel.connectHealthData(asOf: day(0))

        #expect(!viewModel.hasNoActivities)
    }

    @Test("dailyLoadSplit(for:) reports only a planned bar for a planned-but-not-yet-performed day (MVP2-30)")
    func dailyLoadSplitPlannedOnlyWhenNotYetPerformed() async throws {
        let (store, stores) = makeStores()
        // Zone settings needed for `TRIMPPlanEstimator` to project a non-zero load for the
        // `.heartRateZone(2)` workout below.
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        let workout = StructuredWorkout(
            name: "Easy Run", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(2))])]
        )
        let plan = PlannedActivity(workoutID: workout.id, date: day(0))
        try await store.upsert([workout])
        try await store.upsert([plan])
        await viewModel.load(asOf: day(0))

        let split = viewModel.dailyLoadSplit(for: viewModel.displayedPeriodStart, asOf: day(0))

        #expect(split.planned.contains { $0.load > 0 })
        #expect(split.actual.isEmpty)
    }

    @Test("dailyLoadSplit(for:) reports both bars, independently, once a planned day is also performed (MVP2-30)")
    func dailyLoadSplitReportsBothOnceAlsoPerformed() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        let workout = StructuredWorkout(
            name: "Easy Run", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(2))])]
        )
        let plan = PlannedActivity(workoutID: workout.id, date: day(0))
        // A bit more load than the plan's own estimate -- the concrete "performed more than
        // predicted" case from the MVP2-30 report this split exists to show correctly.
        let activity = Activity(
            source: .manual, sport: .running, start: day(0), duration: 2400, perceivedExertion: 5
        )
        try await store.upsert([workout])
        try await store.upsert([plan])
        try await store.upsert([activity])
        await viewModel.load(asOf: day(0))

        let split = viewModel.dailyLoadSplit(for: viewModel.displayedPeriodStart, asOf: day(0))

        #expect(split.planned.contains { $0.load > 0 })
        #expect(split.actual.contains { $0.load > 0 })
        // Both computed independently -- unlike `FitnessMetrics.load`'s either/or merge rule,
        // the plan's own original estimate must still be there, not replaced by the actual figure.
        let plannedDay = split.planned.first { calendar(for: athlete).isDate($0.day, inSameDayAs: day(0)) }
        let actualDay = split.actual.first { calendar(for: athlete).isDate($0.day, inSameDayAs: day(0)) }
        #expect(plannedDay?.load != actualDay?.load)
    }

    @Test("dailyLoadSplit(for:) reports only an actual bar for a completed activity with no matching plan (MVP2-30)")
    func dailyLoadSplitActualOnlyWithNoPlan() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        let activity = Activity(
            source: .manual, sport: .running, start: day(0), duration: 1800, perceivedExertion: 4
        )
        try await store.upsert([activity])
        await viewModel.load(asOf: day(0))

        let split = viewModel.dailyLoadSplit(for: viewModel.displayedPeriodStart, asOf: day(0))

        #expect(split.actual.contains { $0.load > 0 })
        #expect(split.planned.isEmpty)
    }

    @Test("dailyLoadSplit(for:asOf:) doesn't show a planned bar for a day before today that was never performed (MVP2-30)")
    func dailyLoadSplitExcludesPastNeverPerformedPlans() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(5))

        let workout = StructuredWorkout(
            name: "Easy Run", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(2))])]
        )
        // Dated before `today` and never performed -- unlike a still-upcoming plan, this should
        // read as genuinely missed, not as a bar the chart keeps showing indefinitely (matching
        // DailyLoadSeries/StatisticsCalculator.periodStats's own today-or-later merge rule for a
        // plan's contribution).
        let pastPlan = PlannedActivity(workoutID: workout.id, date: day(2))
        try await store.upsert([workout])
        try await store.upsert([pastPlan])
        await viewModel.load(asOf: day(5))

        let split = viewModel.dailyLoadSplit(for: viewModel.displayedPeriodStart, asOf: day(5))

        #expect(split.planned.isEmpty)
    }

    @Test("dailyLoadSplit(for:asOf:) reuses its cached result until the underlying data actually changes (MVP2-30)")
    func dailyLoadSplitCachesUntilDataChanges() async throws {
        let (store, stores) = makeStores()
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        await viewModel.load(asOf: day(0))

        let first = viewModel.dailyLoadSplit(for: viewModel.displayedPeriodStart, asOf: day(0))
        #expect(first.actual.isEmpty)

        // Added directly through the store, bypassing `viewModel`/`model` entirely -- a stale
        // cache that only invalidates on navigation (rather than on the activity/plan/workout
        // counts this cache is actually keyed on) would still report the old, empty split here.
        let activity = Activity(
            source: .manual, sport: .running, start: day(0), duration: 1800, perceivedExertion: 4
        )
        try await store.upsert([activity])
        await viewModel.load(asOf: day(0))

        let second = viewModel.dailyLoadSplit(for: viewModel.displayedPeriodStart, asOf: day(0))
        #expect(second.actual.contains { $0.load > 0 })
    }

    private func calendar(for athlete: AthleteProfile) -> Calendar {
        MicroCycleViewModel.calendar(for: athlete)
    }
}

@MainActor
final class FakeRefresher: ActivityRefreshing {
    private(set) var callCount = 0
    private(set) var authorizationRequested = false
    private let shouldThrow: Bool

    init(shouldThrow: Bool = false) {
        self.shouldThrow = shouldThrow
    }

    struct Boom: Error {}

    private(set) var resyncCallCount = 0
    private(set) var readRoutesAgainCount = 0

    func readRoutesAgain() async {
        readRoutesAgainCount += 1
    }

    func refreshActivities(asOf today: Date) async throws {
        callCount += 1
        if shouldThrow { throw Boom() }
    }

    func resyncActivities(asOf today: Date) async throws {
        resyncCallCount += 1
        if shouldThrow { throw Boom() }
    }

    func requestAuthorization() async throws {
        authorizationRequested = true
        if shouldThrow { throw Boom() }
    }
}

/// Unlike `FakeRefresher`, which just counts calls, this actually drives `model.importActivities(from:)`
/// with a stub `ActivityImporting` — so a test can assert the real end-to-end effect of a refresh/
/// connect on `model` (and therefore on anything, like `MicroCycleViewModel.hasNoActivities`, that's
/// derived from it), the way the app's real `TrainingAppEnvironment` does.
@MainActor
private final class ModelBackedFakeRefresher: ActivityRefreshing {
    private let model: TrainingModel
    private let importer: any ActivityImporting

    init(model: TrainingModel, importer: any ActivityImporting = StubImporter()) {
        self.model = model
        self.importer = importer
    }

    func refreshActivities(asOf today: Date) async throws {
        try await model.importActivities(from: importer, asOf: today)
    }

    func resyncActivities(asOf today: Date) async throws {
        try await model.resyncActivities(from: importer, asOf: today)
    }

    func requestAuthorization() async throws {}
}

private struct StubImporter: ActivityImporting {
    func importActivities(since anchor: ImportAnchor?) async throws -> ImportResult {
        ImportResult(upserted: [], deletedSources: [], anchor: ImportAnchor(data: Data([1])))
    }
}

/// Unlike `StubImporter`, actually hands back `activities` as freshly "imported" -- lets a test
/// assert `MicroCycleViewModel.overlapWarningCount` (MVP1-67) is live through `connectHealthData(asOf:)`/
/// `resyncActivities(asOf:)` specifically, not just `refresh(asOf:)`.
private struct OverlapProducingImporter: ActivityImporting {
    let activities: [Activity]

    func importActivities(since anchor: ImportAnchor?) async throws -> ImportResult {
        ImportResult(upserted: activities, deletedSources: [], anchor: ImportAnchor(data: Data([1])))
    }
}

/// A `RaceStore` that counts `races(in:)` reads, to see how many times a view model loads its model.
private actor CountingRaceStore: RaceStore {
    private let base: InMemoryStore
    private(set) var reads = 0

    init(base: InMemoryStore) { self.base = base }

    func races(in range: ClosedRange<Date>) async throws -> [Race] {
        reads += 1
        return try await base.races(in: range)
    }
    func race(id: UUID) async throws -> Race? { try await base.race(id: id) }
    func upsert(_ races: [Race]) async throws { try await base.upsert(races) }
    func deleteRace(id: UUID) async throws { try await base.deleteRace(id: id) }
}
