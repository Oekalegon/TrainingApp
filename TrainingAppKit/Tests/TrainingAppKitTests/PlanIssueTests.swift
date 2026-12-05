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
}
