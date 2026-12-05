import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Selected and marked days in the Mac calendar (MAC-111)")
struct MonthCalendarDayTests {
    /// Tuesday 14 November 2023, 22:13 UTC.
    private let today = Date(timeIntervalSince1970: 1_700_000_000)

    private func date(_ offset: Int) -> Date {
        today.addingTimeInterval(Double(offset) * 86_400)
    }

    private let steady = StructuredWorkout(
        name: "Steady", sport: .running,
        blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(3600), target: .heartRateZone(2))])]
    )

    private func makeViewModel(
        plans: [PlannedActivity] = [], activities: [Activity] = []
    ) async throws -> MonthCalendarViewModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, trainingPlanStore: store
        )
        try await store.upsert([steady])
        try await store.upsert(plans)
        try await store.upsert(activities)
        let model = TrainingModel(stores: stores, athlete: .fixture())
        let viewModel = MonthCalendarViewModel(model: model, today: today)
        await viewModel.load(asOf: today)
        return viewModel
    }

    private func start(_ offset: Int, in viewModel: MonthCalendarViewModel) -> Date {
        viewModel.calendar.startOfDay(for: date(offset))
    }

    private func starts(_ offsets: [Int], in viewModel: MonthCalendarViewModel) -> Set<Date> {
        Set(offsets.map { start($0, in: viewModel) })
    }

    @Test("A click selects one day, in place of the days before")
    func click() async throws {
        let viewModel = try await makeViewModel()

        viewModel.select(days: [date(1)])
        viewModel.select(days: [date(3)])

        #expect(viewModel.selectedDays == starts([3], in: viewModel))
        #expect(viewModel.isSelected(day: date(3)))
        #expect(!viewModel.isSelected(day: date(1)))
    }

    @Test("Shift selects from the day clicked before, either way")
    func extend() async throws {
        let viewModel = try await makeViewModel()

        viewModel.select(days: [date(3)], mode: .extend)
        #expect(viewModel.selectedDays == starts([3], in: viewModel))
        viewModel.select(days: [date(6)], mode: .extend)
        #expect(viewModel.selectedDays == starts([3, 4, 5, 6], in: viewModel))
        viewModel.select(days: [date(1)], mode: .extend)
        #expect(viewModel.selectedDays == starts([1, 2, 3], in: viewModel))
    }

    @Test("Command adds a day and takes it out again")
    func toggle() async throws {
        let viewModel = try await makeViewModel()

        viewModel.select(days: [date(1)])
        viewModel.select(days: [date(4)], mode: .toggle)
        #expect(viewModel.selectedDays == starts([1, 4], in: viewModel))
        viewModel.select(days: [date(1)], mode: .toggle)
        #expect(viewModel.selectedDays == starts([4], in: viewModel))
        viewModel.select(days: [date(4)], mode: .toggle)
        #expect(viewModel.selectedDays.isEmpty)
        // Nothing left to extend from.
        viewModel.select(days: [date(6)], mode: .extend)
        #expect(viewModel.selectedDays == starts([6], in: viewModel))
    }

    @Test("A week's totals select its days; Shift keeps the whole of the week it starts from")
    func week() async throws {
        let viewModel = try await makeViewModel()
        let weeks = viewModel.weeks(asOf: today)
        let second = weeks[1].days.map(\.date)

        viewModel.select(days: second)
        #expect(viewModel.selectedDays == Set(second))
        #expect(viewModel.isSelected(weeks[1]))
        #expect(!viewModel.isSelected(weeks[2]))

        viewModel.select(days: [weeks[0].days[6].date], mode: .extend)
        #expect(viewModel.selectedDays == Set([weeks[0].days[6].date] + second))

        viewModel.select(days: weeks[2].days.map(\.date), mode: .extend)
        #expect(viewModel.selectedDays == Set(second + weeks[2].days.map(\.date)))
    }

    @Test("Command on a week half selected selects all of it, and again takes it out")
    func toggleWeek() async throws {
        let viewModel = try await makeViewModel()
        let days = viewModel.weeks(asOf: today)[1].days.map(\.date)

        viewModel.select(days: [days[2]])
        viewModel.select(days: days, mode: .toggle)
        #expect(viewModel.selectedDays == Set(days))
        viewModel.select(days: days, mode: .toggle)
        #expect(viewModel.selectedDays.isEmpty)
    }

    @Test("Days and a workout are never selected together, so Delete leaves the workouts of selected days")
    func exclusive() async throws {
        let planned = PlannedActivity(workoutID: steady.id, date: date(2))
        let viewModel = try await makeViewModel(plans: [planned])

        viewModel.select(planID: planned.id)
        viewModel.select(days: [date(2)])
        #expect(viewModel.selectedEntryID == nil)
        await viewModel.deleteSelected(asOf: today)
        #expect(viewModel.plan(id: planned.id) != nil)

        viewModel.select(planID: planned.id)
        #expect(viewModel.selectedDays.isEmpty)

        viewModel.select(days: [date(2)])
        viewModel.startPlanning(on: date(3), asOf: today)
        #expect(viewModel.selectedDays.isEmpty)

        viewModel.select(days: [date(2)])
        viewModel.deselect()
        #expect(viewModel.selectedDays.isEmpty)
    }

    @Test("The graphs mark each run of selected days, cut off at their ends")
    func marks() async throws {
        let viewModel = try await makeViewModel()
        let range = viewModel.graphRange()
        viewModel.select(days: [date(1), date(2), date(3)])
        viewModel.select(days: [date(6)], mode: .toggle)
        viewModel.select(days: [date(200)], mode: .toggle)

        let marks = viewModel.dayMarks(in: range)

        #expect(marks.map(\.kind) == [.selection, .selection])
        #expect(marks.map(\.days) == [
            start(1, in: viewModel)...start(3, in: viewModel), start(6, in: viewModel)...start(6, in: viewModel),
        ])
        #expect(marks[1].span.lowerBound == start(6, in: viewModel).addingTimeInterval(-43_200))
        #expect(marks[1].span.upperBound == start(6, in: viewModel).addingTimeInterval(43_200))
    }

    /// A week and more of runs far longer than someone without history is used to, from tomorrow.
    private func hardBlock() async throws -> MonthCalendarViewModel {
        let plans = (1...10).map { PlannedActivity(workoutID: steady.id, date: date($0), expectedLoadOverride: 400) }
        let viewModel = try await makeViewModel(plans: plans)
        await viewModel.reloadIssues(asOf: today)
        return viewModel
    }

    @Test("A day says what is wrong on it, an error before a warning")
    func dayIssues() async throws {
        let viewModel = try await hardBlock()
        let error = try #require(viewModel.issueErrors.first)

        let found = try #require(viewModel.dayIssues(on: error.firstDay))

        #expect(found.severity == .risk)
        #expect(found.lines.first?.hasPrefix("Error: ") == true)
        let on = (viewModel.planIssues ?? []).filter { $0.covers(error.firstDay, calendar: viewModel.calendar) }
        #expect(found.lines.count == on.count)
        #expect(found.description.contains(error.title))
        #expect(viewModel.dayIssues(on: date(-3)) == nil)
        // Whatever the sidebar shows or has picked.
        viewModel.clearShownIssue()
        #expect(viewModel.dayIssues(on: error.firstDay) == found)
    }

    @Test("The issue picked in the sidebar is marked in the graphs, over the selected days")
    func issueMarks() async throws {
        let viewModel = try await hardBlock()
        let issue = try #require(viewModel.issueErrors.first)
        await viewModel.show(issueID: issue.id, asOf: today)
        viewModel.select(days: [date(1)])

        let marks = viewModel.dayMarks(in: viewModel.graphRange())

        #expect(marks.map(\.kind) == [.selection, .issue(.risk)])
        #expect(marks.last?.days.lowerBound == viewModel.calendar.startOfDay(for: issue.firstDay))
        viewModel.clearShownIssue()
        #expect(viewModel.dayMarks(in: viewModel.graphRange()).map(\.kind) == [.selection])
    }

    @Test("A selected workout to come has a dot on its day, on the planned bar and the lines")
    func plannedDot() async throws {
        let planned = PlannedActivity(workoutID: steady.id, date: date(2), expectedLoadOverride: 70)
        let viewModel = try await makeViewModel(plans: [planned])
        let graph = try #require(viewModel.graph)
        #expect(viewModel.workoutDot(in: graph) == nil)

        viewModel.select(planID: planned.id)
        let dot = try #require(viewModel.workoutDot(in: graph))

        #expect(dot.day == start(2, in: viewModel))
        #expect(dot.load == 70)
        let metrics = try #require(graph.metrics.first { $0.day == dot.day })
        #expect(dot.form == metrics.tsb)
        #expect(dot.fitness == metrics.ctl)
        #expect(dot.fatigue == metrics.atl)
    }

    @Test("A done workout's dot is on the day it was done, whichever way it is selected")
    func doneDot() async throws {
        let activity = Activity(source: .manual, sport: .running, start: date(-2), duration: 1800, perceivedExertion: 5)
        let planned = PlannedActivity(workoutID: steady.id, date: date(-3), completedActivityID: activity.id)
        let viewModel = try await makeViewModel(plans: [planned], activities: [activity])
        let graph = try #require(viewModel.graph)

        for id in [activity.id, planned.id] {
            viewModel.select(planID: id)
            let dot = try #require(viewModel.workoutDot(in: graph))
            #expect(dot.day == start(-2, in: viewModel))
            #expect(dot.load == graph.loads.actual.first?.load)
        }
    }

    @Test("A workout done but not uploaded has no dot on a load bar")
    func notUploadedDot() async throws {
        let planned = PlannedActivity(workoutID: steady.id, date: date(-1), completedActivityID: UUID())
        let viewModel = try await makeViewModel(plans: [planned])
        let graph = try #require(viewModel.graph)

        viewModel.select(planID: planned.id)

        #expect(viewModel.workoutDot(in: graph)?.load == nil)
        #expect(viewModel.workoutDot(in: graph)?.day == start(-1, in: viewModel))
    }

    @Test("A selected workout has no dot once its day is out of the weeks shown, though still on the graph")
    func dotOutsideGrid() async throws {
        // 28 October: before November's grid in one case, within the two weeks the graph shows before it.
        let planned = PlannedActivity(workoutID: steady.id, date: date(-24))
        let viewModel = try await makeViewModel(plans: [planned])
        let graph = try #require(viewModel.graph)
        #expect(graph.days.contains(start(-24, in: viewModel)))
        #expect(!viewModel.gridRange().contains(start(-24, in: viewModel)))

        viewModel.select(planID: planned.id)

        #expect(viewModel.workoutDot(in: graph) == nil)
    }

    @Test("A day's issues say that the check may be off when a workout wasn't uploaded")
    func dayIssuesNote() async throws {
        let viewModel = try await hardBlock()
        let error = try #require(viewModel.issueErrors.first)
        #expect(viewModel.dayIssues(on: error.firstDay)?.note == nil)

        viewModel.issueNotUploadedCount = 1
        let found = try #require(viewModel.dayIssues(on: error.firstDay))

        #expect(found.note == viewModel.issueNote)
        #expect(found.description.hasSuffix("this check may be off."))
    }

    @Test("A failed check is said in the status bar, after what else went wrong")
    func failedCheck() async throws {
        let viewModel = try await makeViewModel()
        #expect(viewModel.statusError == nil)

        viewModel.issueFailure = "The plan couldn't be checked."
        #expect(viewModel.statusError == "The plan couldn't be checked.")

        viewModel.errorMessage = "The calendar couldn't be read."
        #expect(viewModel.statusError == "The calendar couldn't be read.")
    }

    @Test("A week's totals say which week a click selects")
    func weekHint() async throws {
        let viewModel = try await makeViewModel()
        let week = viewModel.weeks(asOf: today)[2]

        let hint = viewModel.selectionHint(for: week, locale: Locale(identifier: "en_GB"))

        #expect(hint == "Select the week of 13 November")
    }
}
