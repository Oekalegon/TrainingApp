import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("FormCard (IOS-104)")
struct FormCardTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }()

    private let locale = Locale(identifier: "en_NL")

    /// The start of the day `offset` days from 1 June 2026.
    private func day(_ offset: Int) -> Date {
        let first = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1))!
        return calendar.date(byAdding: .day, value: offset, to: first)!
    }

    @Test("the window stays around today while it holds the whole period", arguments: [-35, -7, 0, 15])
    func windowAroundToday(start: Int) {
        let window = FormCard.window(showing: day(start)...day(start + 6), asOf: day(0), calendar: calendar)

        #expect(window == FormGraph.window(around: day(0), calendar: calendar))
    }

    @Test("a period outside it, also partly, gets the window around its first day", arguments: [-100, -36, 16, 300])
    func windowAroundThePeriod(start: Int) {
        let window = FormCard.window(showing: day(start)...day(start + 6), asOf: day(0), calendar: calendar)

        #expect(window == FormGraph.window(around: day(start), calendar: calendar))
    }

    @Test("form is written with its sign, and nothing around zero as a plain zero")
    func formText() {
        #expect(FormCard.formText(-5.4, locale: locale) == "-5")
        #expect(FormCard.formText(7.6, locale: locale) == "+8")
        #expect(FormCard.formText(-0.3, locale: locale) == "0")
    }

    @Test("a total's bar fills to what is done of the plan, no further than all of it")
    func fraction() {
        #expect(FormCardTotal(kind: .load, done: 250, planned: 500).fraction == 0.5)
        #expect(FormCardTotal(kind: .load, done: 600, planned: 500).fraction == 1)
        #expect(FormCardTotal(kind: .load, done: 0, planned: 500).fraction == 0)
        #expect(FormCardTotal(kind: .load, done: 250, planned: 0).fraction == nil)
    }

    @Test("totals are written in their units, and say when nothing is planned")
    func totalTexts() {
        let time = FormCardTotal(kind: .time, done: 8580, planned: 16860)
        let distance = FormCardTotal(kind: .distance, done: 22_000, planned: 43_000)

        #expect(time.doneText(locale: locale) == "2:23")
        #expect(time.plannedText(locale: locale) == "of 4:41 planned")
        #expect(distance.doneText(locale: locale) == "22 km")
        #expect(distance.spokenText(locale: locale) == "Main sport distance: 22 kilometres of 43 kilometres planned")
        #expect(FormCardTotal(kind: .distance, done: 0, planned: 0).doneText(locale: locale) == "0 m")
        #expect(FormCardTotal(kind: .load, done: 12, planned: 0).plannedText(locale: locale) == "none planned")
        #expect(FormCardTotal(kind: .load, done: 12, planned: 0).spokenText(locale: locale) == "Load: 12, none planned")
    }

    @Test("a period longer than the window's days after its first gets a window up to its last day")
    func windowAroundALongPeriod() {
        let window = FormCard.window(showing: day(100)...day(130), asOf: day(0), calendar: calendar)

        #expect(window == day(65)...day(130))
    }

    @Test("a period of two weeks fits the window around its first day")
    func windowAroundTwoWeeks() {
        let window = FormCard.window(showing: day(100)...day(113), asOf: day(0), calendar: calendar)

        #expect(window == FormGraph.window(around: day(100), calendar: calendar))
    }

    @Test("a day of another year is headed with its year")
    func titleWithYear() {
        let graph = FormGraph.make(
            metrics: [], window: day(360)...day(370), asOf: day(0), calendar: calendar
        )
        let card = FormCard(
            graph: graph, shownPeriod: day(360)...day(366), figuresDay: day(366),
            totals: FormCardTotals(
                distance: FormCardTotal(kind: .distance, done: 0, planned: 0),
                time: FormCardTotal(kind: .time, done: 0, planned: 0),
                load: FormCardTotal(kind: .load, done: 0, planned: 0)
            )
        )

        #expect(card.title(locale: locale) == "Expected form on 2 Jun 2027")
    }

    @Test("the distance is headed and spoken with its sport")
    func distanceNamesItsSport() {
        let distance = FormCardTotal(kind: .distance, done: 0, planned: 0, sportName: "Cycling")

        #expect(distance.title == "Cycling")
        #expect(distance.spokenText(locale: locale).hasPrefix("Cycling distance: "))
    }

    @Test("a total that isn't loaded says so, rather than nothing done or planned")
    func notLoadedTotal() {
        let total = FormCardTotal(kind: .load, done: 0, planned: 500, isLoaded: false)

        #expect(total.doneText(locale: locale) == "–")
        #expect(total.plannedText(locale: locale) == "not loaded")
        #expect(total.spokenText(locale: locale) == "Load: not loaded")
        #expect(total.fraction == nil)
    }
}

@MainActor
@Suite("MicroCycleViewModel form card (IOS-104)")
struct MicroCycleViewModelFormCardTests {
    private let athlete = AthleteProfile.fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)

    private var calendar: Calendar { MicroCycleViewModel.calendar(for: athlete) }

    /// The third day of a week.
    private var today: Date {
        let week = calendar.dateInterval(of: .weekOfYear, for: Date(timeIntervalSince1970: 1_700_000_000))!
        return calendar.date(byAdding: .day, value: 2, to: week.start)!
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: today)!
    }

    private func activity(_ offset: Int, sport: Sport = .running, minutes: Double = 60, kilometres: Double? = 10) -> Activity {
        let start = day(offset).addingTimeInterval(8 * 3600)
        let samples = stride(from: 0.0, through: minutes * 60, by: 5).map {
            HeartRateSample(time: start.addingTimeInterval($0), bpm: 150)
        }
        return Activity(
            source: .healthKit(UUID()), sport: sport, start: start, duration: minutes * 60,
            distanceMeters: kilometres.map { $0 * 1000 }, heartRate: samples
        )
    }

    private let fiveKilometres = StructuredWorkout(
        name: "Five", sport: .running,
        blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .distance(5000), target: .heartRateZone(2))])]
    )

    private func makeViewModel(
        activities: [Activity] = [], plans: [PlannedActivity] = []
    ) async throws -> (MicroCycleViewModel, TrainingModel) {
        let store = InMemoryStore()
        try await store.upsert(activities)
        try await store.upsert([fiveKilometres])
        try await store.upsert(plans)
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, fitnessMetricsCacheStore: store
        )
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: today)
        await viewModel.load(asOf: today)
        return (viewModel, model)
    }

    @Test("the week view's own load covers the cards of the displayed week and its neighbors")
    func loadCoversTheCards() async throws {
        let (viewModel, _) = try await makeViewModel(activities: [activity(-60)])

        for offset in -1...1 {
            let start = try #require(viewModel.periodDates(offsetPeriods: offset).first)
            #expect(viewModel.formCard(for: start, asOf: today).graph.coversWindow)
        }
    }

    @Test("the form, its figures and graph, is left out without form data")
    func formOnlyWithData() async throws {
        let (empty, _) = try await makeViewModel()
        let (filled, _) = try await makeViewModel(activities: [activity(-10)])

        #expect(!empty.formCard(for: empty.displayedPeriodStart, asOf: today).showsForm)
        #expect(filled.formCard(for: filled.displayedPeriodStart, asOf: today).showsForm)
    }

    @Test("this week's card shows today's figures")
    func currentWeek() async throws {
        let (viewModel, _) = try await makeViewModel(activities: [activity(-60), activity(-1)])

        let card = viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today)

        #expect(card.figuresDay == today)
        #expect(card.title() == "Form today")
        #expect(card.figures?.form == viewModel.metrics(on: today)?.tsb)
        #expect(card.shownPeriod == viewModel.displayedPeriodStart...day(4))
    }

    @Test("another week's card shows its last day's figures, with the graph around it", arguments: [-10, 10])
    func otherWeek(weeks: Int) async throws {
        let (viewModel, _) = try await makeViewModel(activities: [activity(-100)])
        viewModel.goToPeriod(containing: day(weeks * 7))
        await viewModel.load(asOf: today)

        let card = viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today)

        #expect(card.figuresDay == day(weeks * 7 + 4))
        #expect(card.graph.coversWindow)
        #expect(card.graph.window.contains(card.shownPeriod.lowerBound))
        #expect(card.figures?.form == viewModel.metrics(on: card.figuresDay)?.tsb)
        #expect(card.title().hasPrefix(weeks < 0 ? "Form on " : "Expected form on "))
    }

    @Test("planned counts all of the week's plan, done or missed or to come; done counts the activities")
    func totals() async throws {
        var run = activity(-2)
        let done = PlannedActivity(workoutID: fiveKilometres.id, date: day(-2), completedActivityID: run.id)
        run.linkedPlanID = done.id
        let missed = PlannedActivity(workoutID: fiveKilometres.id, date: day(-1))
        let toCome = PlannedActivity(workoutID: fiveKilometres.id, date: day(2))
        let nextWeek = PlannedActivity(workoutID: fiveKilometres.id, date: day(7))
        let (viewModel, _) = try await makeViewModel(
            activities: [run, activity(-1, sport: .cycling, minutes: 30, kilometres: 20)],
            plans: [done, missed, toCome, nextWeek]
        )

        let totals = viewModel.formCardTotals(for: viewModel.displayedPeriodStart, asOf: today)

        #expect(totals.distance.done == 10_000)
        #expect(totals.distance.planned == 15_000)
        #expect(totals.time.done == 5400)
        #expect(totals.time.planned > 0)
        let scored = viewModel.activities(on: day(-2)) + viewModel.activities(on: day(-1))
        #expect(totals.load.done == scored.reduce(0) { $0 + (viewModel.trainingLoad(for: $1) ?? 0) })
        #expect(totals.load.planned > 0)
    }

    @Test("an empty week has nothing done and nothing planned")
    func emptyWeek() async throws {
        let (viewModel, _) = try await makeViewModel()

        let card = viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today)

        #expect(card.figures == nil)
        #expect(card.totals.all.map(\.done) == [0, 0, 0])
        #expect(card.totals.all.map(\.planned) == [0, 0, 0])
    }

    @Test("the totals follow a new plan and a new race")
    func totalsFollowChanges() async throws {
        let (viewModel, model) = try await makeViewModel()
        let start = viewModel.displayedPeriodStart
        #expect(viewModel.formCardTotals(for: start, asOf: today).distance.planned == 0)

        try await model.add(PlannedActivity(workoutID: fiveKilometres.id, date: day(1)), asOf: today)
        #expect(viewModel.formCardTotals(for: start, asOf: today).distance.planned == 5000)

        try await model.add(Race(name: "Ten", date: day(3), priority: .secondary, distanceMeters: 10_000), asOf: today)
        #expect(viewModel.formCardTotals(for: start, asOf: today).distance.planned == 15_000)
    }

    @Test("today as the first or the last day of the week heads the card", arguments: [-2, 4])
    func todayAtAnEnd(offset: Int) async throws {
        let (viewModel, _) = try await makeViewModel(activities: [activity(-60)])

        let card = viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: day(offset))

        #expect(card.figuresDay == day(offset))
        #expect(card.title() == "Form today")
    }

    @Test("a week the model doesn't hold shows as not loaded")
    func weekNotLoaded() async throws {
        let (viewModel, model) = try await makeViewModel(activities: [activity(-60), activity(-1)])

        try await model.load(in: day(300)...day(306), asOf: today)
        let card = viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today)

        #expect(card.totals.all.map(\.isLoaded) == [false, false, false])
        #expect(card.missingFiguresText == "Not loaded")
    }

    @Test("after a failed load the card shows as not loaded")
    func failedLoad() async throws {
        let store = InMemoryStore()
        let activities = FailingActivityStore(base: store)
        let stores = StoreSet(
            activityStore: activities, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, fitnessMetricsCacheStore: store
        )
        let viewModel = MicroCycleViewModel(
            model: TrainingModel(stores: stores, athlete: athlete), refresher: FakeRefresher(), today: today
        )
        await activities.setFailsRangeReads(true)

        await viewModel.load(asOf: today)
        let card = viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today)

        #expect(card.figures == nil)
        #expect(card.totals.all.map(\.isLoaded) == [false, false, false])
    }

    @Test("an empty week that is loaded doesn't show as not loaded")
    func emptyWeekIsLoaded() async throws {
        let (viewModel, _) = try await makeViewModel()

        let card = viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today)

        #expect(card.totals.all.map(\.isLoaded) == [true, true, true])
        #expect(card.missingFiguresText == "No figures")
    }

    @Test("a new day loads what the graph has moved on to")
    func dayChanged() async throws {
        let (viewModel, _) = try await makeViewModel(activities: [activity(-60)])
        let start = viewModel.displayedPeriodStart
        #expect(!viewModel.formCard(for: start, asOf: day(8)).graph.coversWindow)

        await viewModel.dayChanged(asOf: day(8))

        #expect(viewModel.formCard(for: start, asOf: day(8)).graph.coversWindow)
    }

    @Test("a micro-cycle longer than the window's days ahead has all of itself in its graph")
    func longMicroCycle() async throws {
        let store = InMemoryStore()
        let micro = TrainingCycle(level: .micro, phase: .build, name: "Long", dateRange: day(100)...day(129))
        try await store.upsert([micro])
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, fitnessMetricsCacheStore: store
        )
        let viewModel = MicroCycleViewModel(
            model: TrainingModel(stores: stores, athlete: athlete), refresher: FakeRefresher(), today: today
        )
        viewModel.goToPeriod(containing: day(100))
        await viewModel.load(asOf: today)
        viewModel.goToPeriod(containing: day(100))
        await viewModel.load(asOf: today)

        let card = viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today)

        #expect(card.shownPeriod == day(100)...day(129))
        #expect(card.graph.window.contains(card.shownPeriod.upperBound))
        #expect(card.graph.coversWindow)
    }

    @Test("loading around another day, as for a search result, keeps this week's card")
    func ensureLoadedKeepsTheCard() async throws {
        let (viewModel, _) = try await makeViewModel(activities: [activity(-60), activity(-1)])
        let before = viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today)

        await viewModel.ensureLoaded(around: day(-300), asOf: today)

        #expect(viewModel.formCard(for: viewModel.displayedPeriodStart, asOf: today) == before)
    }
}
