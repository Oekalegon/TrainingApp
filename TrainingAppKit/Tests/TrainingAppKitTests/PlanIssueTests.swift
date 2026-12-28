import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Errors and warnings in the plan (MAC-109)")
struct PlanIssueTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }

    private func day(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
    }

    private func finding(
        _ date: Date, rule: PlanRule = .tsbBand, severity: Severity = .risk, value: Double = -35, threshold: Double = -30
    ) -> PlanFinding {
        PlanFinding(day: date, rule: rule, severity: severity, value: value, threshold: threshold)
    }

    @Test("Days in a row with the same problem are one issue, with its worst value")
    func run() throws {
        let findings = (8...15).map { finding(day(12, $0), value: $0 == 11 ? -44 : -35) }
        let issues = PlanIssue.group(findings.shuffled(), races: [], calendar: calendar)

        let issue = try #require(issues.first)
        #expect(issues.count == 1)
        #expect(issue.firstDay == day(12, 8))
        #expect(issue.lastDay == day(12, 15))
        #expect(issue.worstValue == -44)
        let days = issue.days(calendar: calendar, locale: Locale(identifier: "en_GB"))
        #expect(days.contains("8"))
        #expect(days.contains("15"))
        #expect(issue.covers(day(12, 12), calendar: calendar))
        #expect(!issue.covers(day(12, 16), calendar: calendar))
    }

    @Test("A day without the problem starts another issue")
    func gap() {
        let issues = PlanIssue.group(
            [finding(day(12, 8)), finding(day(12, 9)), finding(day(12, 11))], races: [], calendar: calendar
        )
        #expect(issues.map(\.firstDay) == [day(12, 8), day(12, 11)])
        #expect(issues.map(\.lastDay) == [day(12, 9), day(12, 11)])
    }

    @Test("A run goes on over a month's end and a change to summer time")
    func boundaries() {
        let findings = [day(3, 28), day(3, 29), day(3, 30), day(3, 31), day(4, 1)].map { finding($0) }
        #expect(PlanIssue.group(findings, races: [], calendar: calendar).count == 1)
    }

    @Test("A tired stretch is one error, with its rest days only warnings (KIT-41)")
    func restDays() throws {
        let findings = [
            finding(day(12, 8), severity: .warning), finding(day(12, 9)), finding(day(12, 10), severity: .warning),
        ]
        let issues = PlanIssue.group(findings, races: [], calendar: calendar)

        let issue = try #require(issues.first)
        #expect(issues.count == 1)
        #expect(issue.severity == .risk)
        #expect([8, 9, 10].map { issue.severity(on: day(12, $0), calendar: calendar) } == [.warning, .risk, .warning])
    }

    @Test("A tired stretch of rest days only is a warning (KIT-41)")
    func restDaysOnly() {
        let findings = [finding(day(12, 8), severity: .warning), finding(day(12, 9), severity: .warning)]
        let issues = PlanIssue.group(findings, races: [], calendar: calendar)
        #expect(issues.map(\.severity) == [.warning])
    }

    @Test("Different problems on the same days stay apart")
    func kinds() {
        let issues = PlanIssue.group(
            [
                finding(day(12, 8)),
                finding(day(12, 9), severity: .warning, value: 30, threshold: 25),
                finding(day(12, 8), rule: .monotony, value: 2.4, threshold: 2),
            ],
            races: [], calendar: calendar
        )
        #expect(issues.count == 3)
        #expect(Set(issues.map(\.title)) == ["Form too low", "Form high: fitness is being lost", "Training too monotonous"])
        #expect(Set(issues.map(\.id)).count == 3)
    }

    @Test("Races on days in a row are two issues, each with its race")
    func raceDays() {
        let races = [
            Race(name: "Relay", date: day(12, 19), priority: .primary),
            Race(name: "Egmond", date: day(12, 20), priority: .primary),
        ]
        let issues = PlanIssue.group(
            races.map { finding($0.date, rule: .raceDayTSB, severity: .warning, value: -4, threshold: 5) },
            races: races, calendar: calendar
        )
        #expect(issues.map(\.title) == ["Form low on the day of Relay", "Form low on the day of Egmond"])
    }

    @Test("Form on race day names the race")
    func raceDay() throws {
        let race = Race(name: "Egmond", date: day(12, 20), priority: .primary)
        let issues = PlanIssue.group(
            [finding(day(12, 20), rule: .raceDayTSB, severity: .warning, value: -4, threshold: 5)],
            races: [race], calendar: calendar
        )
        #expect(try #require(issues.first).title == "Form low on the day of Egmond")
    }

    // MARK: - From the stores

    private func makeViewModel() async -> MonthCalendarViewModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, templateStore: store, trainingPlanStore: store
        )
        let model = TrainingModel(stores: stores, athlete: .fixture())
        let viewModel = MonthCalendarViewModel(model: model)
        await viewModel.load(asOf: day(12, 1))
        return viewModel
    }

    /// A long easy run, far more than someone without any history is used to, on each of `days`.
    private func plan(_ days: [Date], in viewModel: MonthCalendarViewModel) async throws {
        let workout = try BuiltInWorkoutTemplates.easyRun.instantiate(values: [:])
        try await viewModel.model.add(workout, asOf: day(12, 1))
        for date in days {
            try await viewModel.model.add(
                PlannedActivity(workoutID: workout.id, date: date, expectedLoadOverride: 400), asOf: day(12, 1)
            )
        }
    }

    /// Two interval sessions on days in a row, in the active plan with `paradigm`.
    private func intervals(paradigm: TrainingParadigm?) async throws -> [PlanIssue] {
        let viewModel = await makeViewModel()
        try await viewModel.model.save(
            TrainingPlan(name: "Marathon", status: .active, paradigm: paradigm), asOf: day(12, 1)
        )
        let workout = StructuredWorkout(
            name: "Intervals", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(5))])]
        )
        try await viewModel.model.add(workout, asOf: day(12, 1))
        for date in [day(12, 3), day(12, 4)] {
            try await viewModel.model.add(PlannedActivity(workoutID: workout.id, date: date), asOf: day(12, 1))
        }
        await viewModel.reloadIssues(asOf: day(12, 1))
        return try #require(viewModel.planIssues)
    }

    @Test("Hard sessions close together are reported for a plan with a paradigm")
    func paradigmRules() async throws {
        let issue = try #require(try await intervals(paradigm: .polarized8020).first { $0.rule == .hardSessionSpacing })
        // The athlete's time zone is not the test calendar's: the second session's day, as planned.
        #expect(issue.firstDay == MicroCycleViewModel.calendar(for: .fixture()).startOfDay(for: day(12, 4)))
        #expect(issue.title == "Hard sessions too close together")
        #expect(issue.detail.hasPrefix("1 day apart"))
    }

    @Test("A plan without a paradigm has no paradigm issues")
    func noParadigm() async throws {
        #expect(try await intervals(paradigm: nil).allSatisfy { $0.rule != .hardSessionSpacing })
    }

    @Test("In the micro-cycle under way the hard sessions are counted from today, and the intensity is left alone")
    func microUnderWay() async throws {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, templateStore: store, trainingPlanStore: store
        )
        let viewModel = MonthCalendarViewModel(model: TrainingModel(stores: stores, athlete: .fixture()), today: day(12, 1))
        await viewModel.load(asOf: day(12, 1))
        let athleteCalendar = MicroCycleViewModel.calendar(for: .fixture())
        func start(_ date: Date) -> Date { athleteCalendar.startOfDay(for: date) }
        let plan = TrainingPlan(name: "Marathon", status: .active, paradigm: .polarized8020)
        try await viewModel.model.save(plan, asOf: day(12, 1))
        // Today, 2 December, is in the first micro-cycle; the second is still to come.
        try await store.upsert([
            TrainingCycle(level: .micro, phase: .base, name: "Now", dateRange: start(day(12, 1))...start(day(12, 7)), planID: plan.id),
            TrainingCycle(level: .micro, phase: .base, name: "Next", dateRange: start(day(12, 8))...start(day(12, 14)), planID: plan.id),
        ])
        let workout = StructuredWorkout(
            name: "Intervals", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(5))])]
        )
        try await viewModel.model.add(workout, asOf: day(12, 1))
        for date in [day(12, 3), day(12, 5), day(12, 7), day(12, 10)] {
            try await viewModel.model.add(PlannedActivity(workoutID: workout.id, date: date), asOf: day(12, 1))
        }
        await viewModel.reloadIssues(asOf: day(12, 2))

        let issues = try #require(viewModel.planIssues)
        #expect(issues.filter { $0.rule == .hardSessionsPerMicro }.map(\.firstDay) == [start(day(12, 2))])
        let shares = issues.filter { $0.rule == .intensityDistribution }
        #expect(!shares.isEmpty)
        #expect(shares.allSatisfy { $0.firstDay == start(day(12, 8)) })
    }

    @Test("An intensity share is named by what there is too much or too little of")
    func intensityShare() {
        #expect(PlanIssue.intensityTitle(subject: "intensity.high", isAboveLimit: true) == "Too much hard running")
        #expect(PlanIssue.intensityTitle(subject: "speed.max", isAboveLimit: false) == "Too little maximal running")
    }

    @Test("Nothing planned ahead has no issues")
    func nothingPlanned() async throws {
        let viewModel = await makeViewModel()
        await viewModel.reloadIssues(asOf: day(12, 1))

        #expect(viewModel.planIssues == [])
        #expect(viewModel.issueFailure == nil)
        #expect(viewModel.issueSummary.isEmpty)
    }

    @Test("A hard block is reported from today on, beyond the month shown")
    func hardBlock() async throws {
        let viewModel = await makeViewModel()
        let planned = (0..<60).compactMap { calendar.date(byAdding: .day, value: $0, to: day(12, 2)) }
        try await plan(planned, in: viewModel)
        await viewModel.reloadIssues(asOf: day(12, 1))

        let issues = try #require(viewModel.planIssues)
        #expect(!viewModel.issueErrors.isEmpty)
        #expect(issues.allSatisfy { $0.firstDay >= day(12, 1) })
        #expect(!viewModel.issueSummary.isEmpty)
    }

    @Test("A long run done but not uploaded still counts, and is said to be missing")
    func notUploaded() async throws {
        let viewModel = await makeViewModel()
        let long = try BuiltInWorkoutTemplates.easyRun.instantiate(values: [:])
        try await viewModel.model.add(long, asOf: day(12, 1))
        var done = PlannedActivity(workoutID: long.id, date: day(11, 25))
        done.completedActivityID = UUID()
        try await viewModel.model.add(done, asOf: day(12, 1))
        try await viewModel.model.add(PlannedActivity(workoutID: long.id, date: day(12, 3)), asOf: day(12, 1))
        await viewModel.reloadIssues(asOf: day(12, 1))

        #expect(viewModel.planIssues?.contains { $0.rule == .longestRun } == false)
        #expect(viewModel.issueNote?.hasPrefix("1 workout not uploaded") == true)
    }

    // With the cache, as the app runs: without it the model's own series starts at the loaded range.
    @Test("The check agrees with the fitness the graphs show")
    func agreesWithGraph() async throws {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store,
            fitnessMetricsCacheStore: store, templateStore: store, trainingPlanStore: store
        )
        try await store.upsert((1...60).map {
            Activity(
                source: .manual, sport: .running, start: day(12, 1).addingTimeInterval(Double(-$0) * 86_400 + 36_000),
                duration: 3600, perceivedExertion: 4
            )
        })
        let viewModel = MonthCalendarViewModel(model: TrainingModel(stores: stores, athlete: .fixture()), today: day(12, 1))
        await viewModel.load(asOf: day(12, 1))
        try await plan((2...12).map { day(12, $0) }, in: viewModel)
        await viewModel.reloadIssues(asOf: day(12, 1))

        let low = try #require(viewModel.planIssues?.first { $0.rule == .tsbBand && $0.severity == .risk })
        let shown = viewModel.model.metrics.filter { low.covers($0.day, calendar: viewModel.calendar) }.map(\.tsb)
        let lowest = try #require(shown.min())
        #expect(abs(lowest - low.worstValue) < 0.5)
    }

    @Test("A race soon after the last planned workout is checked; one long after isn't")
    func raceAfterPlan() async throws {
        let viewModel = await makeViewModel()
        try await plan([day(12, 2)], in: viewModel)
        try await viewModel.model.add(Race(name: "Soon", date: day(12, 4), priority: .primary), asOf: day(12, 1))
        try await viewModel.model.add(Race(name: "Later", date: day(12, 30), priority: .primary), asOf: day(12, 1))
        await viewModel.reloadIssues(asOf: day(12, 1))

        let issues = try #require(viewModel.planIssues)
        #expect(issues.contains { $0.title == "Form low on the day of Soon" })
        #expect(!issues.contains { $0.title.hasSuffix("Later") })
        #expect(issues.allSatisfy { $0.lastDay <= day(12, 4) })
    }

    @Test("A failed read is said, and takes the list and the marks away")
    func failure() async throws {
        let store = InMemoryStore()
        let races = FailingRaceReadStore(base: store)
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: races, athleteStore: store, templateStore: store, trainingPlanStore: store
        )
        let viewModel = MonthCalendarViewModel(model: TrainingModel(stores: stores, athlete: .fixture()), today: day(12, 1))
        await viewModel.load(asOf: day(12, 1))
        try await plan((2...12).map { day(12, $0) }, in: viewModel)
        await viewModel.reloadIssues(asOf: day(12, 1))
        let issue = try #require(viewModel.planIssues?.first)
        await viewModel.show(issueID: issue.id, asOf: day(12, 1))

        await races.setFailsReads(true)
        await viewModel.reloadIssues(asOf: day(12, 1))

        #expect(viewModel.issueFailure != nil)
        #expect(viewModel.planIssues == nil)
        #expect(viewModel.selectedIssueID == nil)
    }

    @Test("An issue that goes takes its marks with it")
    func gone() async throws {
        let viewModel = await makeViewModel()
        try await plan((2...12).map { day(12, $0) }, in: viewModel)
        await viewModel.reloadIssues(asOf: day(12, 1))
        let issue = try #require(viewModel.planIssues?.first)
        await viewModel.show(issueID: issue.id, asOf: day(12, 1))

        for planned in viewModel.model.plans {
            try await viewModel.model.deletePlan(id: planned.id, asOf: day(12, 1))
        }
        await viewModel.reloadIssues(asOf: day(12, 1))

        #expect(viewModel.planIssues == [])
        #expect(viewModel.selectedIssueID == nil)
    }

    @Test("Picking an issue shows its month and marks its days")
    func show() async throws {
        let viewModel = await makeViewModel()
        let planned = (0..<10).compactMap { calendar.date(byAdding: .day, value: $0, to: day(12, 2).addingTimeInterval(90 * 86_400)) }
        try await plan(planned, in: viewModel)
        await viewModel.reloadIssues(asOf: day(12, 1))
        let issue = try #require(viewModel.issueErrors.first { $0.firstDay > day(12, 31).addingTimeInterval(40 * 86_400) })

        await viewModel.show(issueID: issue.id, asOf: day(12, 1))

        #expect(viewModel.calendar.isDate(viewModel.month, equalTo: issue.firstDay, toGranularity: .month))
        #expect(viewModel.issueMark(on: issue.firstDay) == issue.severity)
        #expect(viewModel.issueMark(on: day(12, 1)) == nil)
        viewModel.clearShownIssue()
        #expect(viewModel.issueMark(on: issue.firstDay) == nil)
    }

    @Test("a broken running day says what is wrong with it")
    func weekdayPreference() {
        #expect(PlanIssue.weekdayTitle(subject: "unavailableDay") == "Run on a day you can't run")
        #expect(PlanIssue.weekdayTitle(subject: "runType.interval") == "Interval run on a day that doesn't allow it")
        #expect(PlanIssue.weekdayDetail(subject: "runsPerDay", value: 2, limit: 1) == "2 runs, you want at most 1")
    }
}
