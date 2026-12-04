import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Races and goals on the Mac calendar (MAC-105)")
struct MonthCalendarRaceTests {
    private let undoManagers = UndoManagers()

    /// Keeps the managers alive: the view model, like a window's content, doesn't.
    private final class UndoManagers {
        private var managers: [UndoManager] = []
        func append(_ manager: UndoManager) { managers.append(manager) }
    }

    /// Tuesday 14 November 2023, 22:13 UTC.
    private let today = Date(timeIntervalSince1970: 1_700_000_000)

    private func day(_ offset: Int) -> Date {
        today.addingTimeInterval(Double(offset) * 86400)
    }

    private func makeViewModel(races: [Race] = [], goals: [Goal] = []) async throws -> (InMemoryStore, MonthCalendarViewModel) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, goalStore: store, trainingPlanStore: store
        )
        try await store.upsert(races)
        try await store.upsert(goals)
        let model = TrainingModel(stores: stores, athlete: .fixture())
        let viewModel = MonthCalendarViewModel(model: model, today: today)
        await viewModel.load(asOf: today)
        return (store, viewModel)
    }

    private func undoManager(for viewModel: MonthCalendarViewModel) -> UndoManager {
        let manager = UndoManager()
        // No run loop closes the groups here.
        manager.groupsByEvent = false
        viewModel.undoManager = manager
        viewModel.now = { [today] in today }
        undoManagers.append(manager)
        return manager
    }

    /// Undoes or redoes, and waits for the change it starts.
    private func settle(_ viewModel: MonthCalendarViewModel, _ action: () -> Void) async {
        action()
        await viewModel.lastChange?.value
    }

    private func race(
        _ name: String, in offset: Int, priority: RacePriority = .primary, meters: Double = 10_000
    ) -> Race {
        Race(name: name, date: day(offset), priority: priority, distanceMeters: meters)
    }

    @Test("Every race is listed, whatever month is shown: those to come nearest first, past ones latest first")
    func lists() async throws {
        let (_, viewModel) = try await makeViewModel(races: [
            race("Far", in: 400), race("Near", in: 3), race("Old", in: -400), race("Last week", in: -7)
        ])

        #expect(viewModel.upcomingRaces(asOf: today).map(\.name) == ["Near", "Far"])
        #expect(viewModel.pastRaces(asOf: today).map(\.name) == ["Last week", "Old"])
    }

    @Test("The time left to a race", arguments: [(0, "today"), (1, "tomorrow"), (13, "in 13 days"), (100, "in 14 weeks")])
    func timing(offset: Int, expected: String) async throws {
        let (_, viewModel) = try await makeViewModel()

        #expect(viewModel.timing(of: race("R", in: offset), asOf: today).hasSuffix("· \(expected)"))
        #expect(!viewModel.timing(of: race("R", in: -3), asOf: today).contains("·"))
    }

    @Test("A day lists its races, the most important first, and clicking one selects it alone")
    func onDays() async throws {
        let tuneUp = race("Tune-up", in: 2, priority: .tertiary)
        let goal = race("The one", in: 2, priority: .primary)
        let (_, viewModel) = try await makeViewModel(races: [tuneUp, goal])

        let found = try #require(viewModel.weeks(asOf: today).flatMap(\.days).first { !$0.races.isEmpty })
        #expect(found.races.map(\.name) == ["The one", "Tune-up"])

        viewModel.select(templateID: BuiltInWorkoutTemplates.easyRun.id)
        viewModel.select(raceID: goal.id)
        #expect(viewModel.selectedRace?.id == goal.id)
        #expect(viewModel.selectedTemplateID == nil)
        viewModel.deselect()
        #expect(viewModel.selectedRace == nil)
    }

    @Test("Showing a race from the list goes to its month")
    func show() async throws {
        let far = race("Far", in: 120)
        let (_, viewModel) = try await makeViewModel(races: [far])

        await viewModel.show(raceID: far.id, asOf: today)

        #expect(viewModel.calendar.isDate(viewModel.month, equalTo: far.date, toGranularity: .month))
        #expect(viewModel.selectedRace?.id == far.id)
    }

    @Test("A new race is stored at once as a secondary 10K, selected, and undone and redone")
    func newRace() async throws {
        let (store, viewModel) = try await makeViewModel()
        let manager = undoManager(for: viewModel)

        #expect(await viewModel.newRace(on: day(5), asOf: today))

        let added = try #require(viewModel.selectedRace)
        #expect(added.priority == .secondary)
        #expect(added.distanceMeters == 10_000)
        #expect(added.date == viewModel.calendar.startOfDay(for: day(5)))
        #expect(viewModel.newItemID == added.id)
        #expect(manager.undoActionName == "New Race")

        await settle(viewModel) { manager.undo() }
        #expect(try await store.race(id: added.id) == nil)
        #expect(viewModel.selectedRaceID == nil)
        #expect(viewModel.allRaces.isEmpty)

        await settle(viewModel) { manager.redo() }
        #expect(try await store.race(id: added.id) == added)
        #expect(viewModel.selectedRaceID == added.id)
    }

    @Test("A double click makes one race or goal")
    func doubleClick() async throws {
        let (_, viewModel) = try await makeViewModel()

        async let first = viewModel.newRace(on: day(5), asOf: today)
        async let second = viewModel.newRace(on: day(5), asOf: today)
        _ = await (first, second)
        #expect(viewModel.allRaces.count == 1)

        async let third = viewModel.newGoal(asOf: today)
        async let fourth = viewModel.newGoal(asOf: today)
        _ = await (third, fourth)
        #expect(viewModel.allGoals.count == 1)
    }

    @Test("A race made on a day of the neighbouring month in the grid leaves the month shown")
    func newRaceInTheGrid() async throws {
        let (_, viewModel) = try await makeViewModel()
        let shown = viewModel.month
        // 1 December 2023, in November's last week.
        let next = try #require(viewModel.calendar.date(byAdding: .month, value: 1, to: shown))

        #expect(await viewModel.newRace(on: next, asOf: today))

        #expect(viewModel.month == shown)
    }

    @Test("A goal changed elsewhere isn't overwritten")
    func goalChangedElsewhere() async throws {
        let original = Goal(name: "G", target: .freeText)
        let (store, viewModel) = try await makeViewModel(goals: [original])
        await viewModel.openGoalEditor(id: original.id)
        let edit = try #require(viewModel.goalEdit(id: original.id))
        var theirs = original
        theirs.notes = "Written on another device"
        try await store.upsert([theirs])

        edit.draft.name = "Mine"
        #expect(await viewModel.save(edit, asOf: today) == false)

        #expect(try await store.goal(id: original.id) == theirs)
        #expect(viewModel.errorMessage?.contains("changed elsewhere") == true)
    }

    @Test("No race is made on a day that has passed")
    func newRaceInThePast() async throws {
        let (_, viewModel) = try await makeViewModel()

        #expect(await viewModel.newRace(on: day(-1), asOf: today) == false)
        #expect(viewModel.allRaces.isEmpty)
        #expect(viewModel.errorMessage != nil)
    }

    @Test("A race dragged to a day moves there, never into the past, and undo moves it back")
    func move() async throws {
        let original = race("R", in: 3)
        let (store, viewModel) = try await makeViewModel(races: [original])
        let manager = undoManager(for: viewModel)
        let drag = try #require(CalendarDrag(text: CalendarDrag.race(original.id).text))

        #expect(viewModel.dropAction(drag, to: day(-1), wantsCopy: false, asOf: today) == nil)
        #expect(viewModel.dropAction(drag, to: day(3), wantsCopy: false, asOf: today) == nil)
        // Option makes no difference: a race isn't copied.
        #expect(viewModel.dropAction(drag, to: day(10), wantsCopy: true, asOf: today) == .move)
        await viewModel.drop(drag, on: day(10), wantsCopy: true, asOf: today)

        #expect(try await store.race(id: original.id)?.date == viewModel.calendar.startOfDay(for: day(10)))
        #expect(viewModel.allRaces.count == 1)
        await settle(viewModel) { manager.undo() }
        #expect(try await store.race(id: original.id) == original)
    }

    @Test("Each change in the inspector is saved and can be undone")
    func edit() async throws {
        let original = race("R", in: 3)
        let (store, viewModel) = try await makeViewModel(races: [original])
        let manager = undoManager(for: viewModel)
        viewModel.select(raceID: original.id)
        await viewModel.openRaceEditor(id: original.id)
        let edit = try #require(viewModel.raceEdit(id: original.id))

        edit.draft.name = "City Run"
        edit.draft.distancePreset = .halfMarathon
        #expect(await viewModel.save(edit, asOf: today))

        let stored = try #require(try await store.race(id: original.id))
        #expect(stored.name == "City Run")
        #expect(stored.distanceMeters == 21_097.5)
        #expect(viewModel.selectedRace == stored)
        #expect(manager.undoActionName == "Change Race")

        await settle(viewModel) { manager.undo() }
        #expect(try await store.race(id: original.id) == original)
    }

    @Test("Nothing changed, nothing saved")
    func unchanged() async throws {
        let original = race("R", in: 3, meters: 12_345.6789)
        let (_, viewModel) = try await makeViewModel(races: [original])
        let manager = undoManager(for: viewModel)
        await viewModel.openRaceEditor(id: original.id)
        let edit = try #require(viewModel.raceEdit(id: original.id))

        #expect(await viewModel.save(edit, asOf: today))

        #expect(!manager.canUndo)
    }

    @Test("A date moved out of the month takes the calendar with it")
    func editDate() async throws {
        let original = race("R", in: 3)
        let (_, viewModel) = try await makeViewModel(races: [original])
        viewModel.select(raceID: original.id)
        await viewModel.openRaceEditor(id: original.id)
        let edit = try #require(viewModel.raceEdit(id: original.id))

        edit.draft.date = day(90)
        await viewModel.save(edit, asOf: today)

        #expect(viewModel.calendar.isDate(viewModel.month, equalTo: day(90), toGranularity: .month))
    }

    @Test("A race changed elsewhere isn't overwritten")
    func changedElsewhere() async throws {
        let original = race("R", in: 3)
        let (store, viewModel) = try await makeViewModel(races: [original])
        await viewModel.openRaceEditor(id: original.id)
        let edit = try #require(viewModel.raceEdit(id: original.id))
        var theirs = original
        theirs.name = "Renamed on the iPhone"
        try await store.upsert([theirs])

        edit.draft.priority = .tertiary
        #expect(await viewModel.save(edit, asOf: today) == false)

        #expect(try await store.race(id: original.id) == theirs)
        #expect(viewModel.errorMessage?.contains("changed elsewhere") == true)
        #expect(viewModel.raceEdit(id: original.id) == nil)
    }

    @Test("An undo leaves a race changed since as it is")
    func undoAfterOtherChange() async throws {
        let original = race("R", in: 3)
        let (store, viewModel) = try await makeViewModel(races: [original])
        let manager = undoManager(for: viewModel)
        #expect(await viewModel.move(raceID: original.id, to: day(10), asOf: today))
        var theirs = try #require(try await store.race(id: original.id))
        theirs.name = "Renamed on the iPhone"
        try await store.upsert([theirs])

        await settle(viewModel) { manager.undo() }

        #expect(try await store.race(id: original.id) == theirs)
        #expect(viewModel.errorMessage != nil)
    }

    @Test("The Delete key deletes the selected race, and undo brings it back")
    func delete() async throws {
        let original = race("R", in: 3)
        let (store, viewModel) = try await makeViewModel(races: [original])
        let manager = undoManager(for: viewModel)
        viewModel.select(raceID: original.id)

        await viewModel.deleteSelected(asOf: today)

        #expect(try await store.race(id: original.id) == nil)
        #expect(viewModel.selectedRaceID == nil)
        #expect(manager.undoActionName == "Delete Race")
        await settle(viewModel) { manager.undo() }
        #expect(try await store.race(id: original.id) == original)
        #expect(viewModel.selectedRaceID == original.id)
    }

    @Test("Goals are made, changed, listed by name, deleted and brought back")
    func goals() async throws {
        let (store, viewModel) = try await makeViewModel(goals: [Goal(name: "Zebra", target: .freeText)])
        let manager = undoManager(for: viewModel)

        #expect(await viewModel.newGoal(asOf: today))
        let id = try #require(viewModel.selectedGoalID)
        #expect(viewModel.allGoals.map(\.name) == ["New Goal", "Zebra"])
        #expect(viewModel.selectedGoal?.target == .freeText)

        await viewModel.openGoalEditor(id: id)
        let edit = try #require(viewModel.goalEdit(id: id))
        edit.draft.name = "Sub-20 5K"
        edit.draft.kind = .time
        edit.draft.distanceText = "5"
        edit.draft.timeText = "19:59"
        #expect(await viewModel.save(edit, asOf: today))
        let stored = try #require(try await store.goal(id: id))
        #expect(stored.name == "Sub-20 5K")
        #expect(stored.target != .freeText)

        await viewModel.deleteSelected(asOf: today)
        #expect(try await store.goal(id: id) == nil)
        await settle(viewModel) { manager.undo() }
        #expect(try await store.goal(id: id) == stored)
        await settle(viewModel) { manager.undo() }
        #expect(try await store.goal(id: id)?.name == "New Goal")
        await settle(viewModel) { manager.undo() }
        #expect(try await store.goal(id: id) == nil)
        #expect(viewModel.errorMessage == nil)
    }
}

@Suite("The Mac's race and goal fields (MAC-105)")
struct RaceGoalDraftTests {
    private let today = Date(timeIntervalSince1970: 1_700_000_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func race(target: SpecificPhaseTarget? = nil, load: Double? = nil, meters: Double = 10_000, in days: Int = 10) -> Race {
        Race(
            name: "R", date: calendar.startOfDay(for: today.addingTimeInterval(Double(days) * 86400)), priority: .primary,
            distanceMeters: meters, specificPhaseTarget: target, expectedLoadOverride: load
        )
    }

    private func draft(_ race: Race, _ system: DistanceSystem = .metric) -> RaceDraft {
        RaceDraft(race, calendar: calendar, distanceSystem: system)
    }

    @Test("Untouched fields keep their exact values", arguments: [DistanceSystem.metric, .imperial])
    func untouched(system: DistanceSystem) {
        let races = [
            race(target: .pace(secondsPerKilometer: 247.3), load: 123.45678, meters: 12_345.6789),
            race(target: .heartRate(beatsPerMinute: 150.5...160.25)),
            race(target: .predictedFromFitness),
            race(target: .perceivedEffort(8), in: -10)
        ]
        for race in races {
            let result = draft(race, system).applied(to: race, asOf: today)
            #expect(result.record == race)
            #expect(result.problems.isEmpty)
        }
    }

    @Test("A target and an expected load are typed in, and taken away again")
    func target() {
        var typed = draft(race())
        typed.targetKind = .pace
        typed.paceText = "4:15"
        typed.loadText = "180"
        let result = typed.applied(to: race(), asOf: today)
        #expect(result.record.specificPhaseTarget == .pace(secondsPerKilometer: 255))
        #expect(result.record.expectedLoadOverride == 180)

        var cleared = draft(result.record)
        cleared.targetKind = .none
        cleared.loadText = ""
        let without = cleared.applied(to: result.record, asOf: today).record
        #expect(without.specificPhaseTarget == nil)
        #expect(without.expectedLoadOverride == nil)
    }

    @Test("A pace per mile is stored per kilometre")
    func imperialPace() {
        var typed = draft(race(), .imperial)
        typed.targetKind = .pace
        typed.paceText = "8:00"
        guard case .pace(let seconds)? = typed.applied(to: race(), asOf: today).record.specificPhaseTarget else {
            Issue.record("No pace")
            return
        }
        #expect(abs(seconds - 480 / 1.609344) < 0.001)
    }

    @Test("A heart rate may be one value or a range, lowest first")
    func heartRate() {
        var typed = draft(race())
        typed.targetKind = .heartRate
        typed.lowerHeartRateText = "150"
        #expect(typed.applied(to: race(), asOf: today).record.specificPhaseTarget == .heartRate(beatsPerMinute: 150...150))
        typed.upperHeartRateText = "140"
        let wrong = typed.applied(to: race(), asOf: today)
        #expect(wrong.record.specificPhaseTarget == nil)
        #expect(wrong.problems.count == 1)
    }

    @Test("What can't be read is left as it was and said, and the rest is saved")
    func problems() {
        var typed = draft(race())
        typed.name = "  "
        typed.distancePreset = .custom
        typed.customDistanceText = "far"
        typed.targetKind = .pace
        typed.paceText = "4"
        typed.loadText = "-3"
        typed.date = today.addingTimeInterval(-5 * 86400)
        typed.priority = .tertiary

        let result = typed.applied(to: race(), asOf: today)

        var expected = race()
        expected.priority = .tertiary
        #expect(result.record.name == expected.name)
        #expect(result.record.date == expected.date)
        #expect(result.record.distanceMeters == expected.distanceMeters)
        #expect(result.record.priority == .tertiary)
        #expect(result.record.specificPhaseTarget == nil)
        #expect(result.problems.count == 5)
    }

    @Test("A goal's amount is typed in kilometres or hours")
    func goalVolume() {
        let goal = Goal(name: "G", target: .freeText)
        var typed = GoalDraft(goal, distanceSystem: .metric)
        typed.kind = .volume
        typed.amountText = "1500"
        #expect(typed.applied(to: goal, asOf: today).record.target
            == .volume(sport: .running, measure: .distanceMeters, amount: 1_500_000, per: .year))
        typed.measure = .durationSeconds
        typed.volumeSport = nil
        typed.period = .week
        typed.amountText = "7,5"
        #expect(typed.applied(to: goal, asOf: today).record.target
            == .volume(sport: nil, measure: .durationSeconds, amount: 27_000, per: .week))
    }

    @Test("An unfinished target isn't saved; notes and the name are")
    func goalUnfinished() {
        let goal = Goal(name: "G", target: .freeText)
        var typed = GoalDraft(goal, distanceSystem: .metric)
        typed.kind = .time
        typed.distanceText = "5"
        typed.notes = "Why not"

        let result = typed.applied(to: goal, asOf: today)

        #expect(result.record.target == .freeText)
        #expect(result.record.notes == "Why not")
        #expect(result.problems.count == 1)
    }

    @Test("An untouched goal stays exactly as it was")
    func goalUntouched() {
        let goals = [
            Goal(name: "A", target: .time(sport: .running, distanceMeters: 5000.4321, seconds: 1199), notes: "n"),
            Goal(name: "B", target: .volume(sport: nil, measure: .durationSeconds, amount: 12_345, per: .month)),
            Goal(name: "C", target: .freeText)
        ]
        for goal in goals {
            #expect(GoalDraft(goal, distanceSystem: .imperial).applied(to: goal, asOf: today).record == goal)
        }
    }

    @Test("Times as typed", arguments: [
        ("20", 1200.0), ("19:30", 1170), ("3:05:00", 11_100), ("0", nil), ("1:75", nil), ("", nil), (":30", nil), ("a:10", nil)
    ] as [(String, Double?)])
    func times(text: String, seconds: Double?) {
        #expect(RaceGoalText.seconds(text) == seconds)
    }
}
