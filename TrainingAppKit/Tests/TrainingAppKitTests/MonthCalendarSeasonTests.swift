import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Season and cycles on the Mac calendar (MAC-106)")
struct MonthCalendarSeasonTests {
    private let undoManagers = UndoManagers()

    /// Keeps the managers alive: the view model, like a window's content, doesn't.
    private final class UndoManagers {
        private var managers: [UndoManager] = []
        func append(_ manager: UndoManager) { managers.append(manager) }
    }

    /// Wednesday 1 November 2023, 00:00 UTC.
    private let start = Date(timeIntervalSince1970: 1_698_796_800)
    private var today: Date { day(13) }

    private func day(_ offset: Int) -> Date {
        start.addingTimeInterval(Double(offset) * 86400)
    }

    private func days(_ first: Int, _ last: Int) -> ClosedRange<Date> {
        day(first)...day(last)
    }

    /// A season: a macro-cycle of two meso-cycles, base (two weeks) and build (two weeks).
    private struct Season {
        var plan: TrainingPlan
        var macro: TrainingCycle
        var base: TrainingCycle
        var build: TrainingCycle
        var weeks: [TrainingCycle]
        var all: [TrainingCycle] { [macro, base, build] + weeks }
    }

    private func season(_ name: String = "Spring", status: PlanStatus = .active) -> Season {
        let plan = TrainingPlan(name: name, status: status, createdDate: start)
        let macro = TrainingCycle(level: .macro, phase: .base, name: name, dateRange: days(0, 27), planID: plan.id)
        let base = TrainingCycle(
            level: .meso, phase: .base, name: "\(name) Meso 1", dateRange: days(0, 13), parentID: macro.id, planID: plan.id
        )
        let build = TrainingCycle(
            level: .meso, phase: .build, name: "\(name) Meso 2", dateRange: days(14, 27), parentID: macro.id, planID: plan.id
        )
        let weeks = (0..<4).map { week in
            TrainingCycle(
                level: .micro, phase: week < 2 ? .base : .build, loadRole: week == 1 ? .recovery : .build,
                name: "\(name) Week \(week + 1)", dateRange: days(week * 7, week * 7 + 6),
                parentID: week < 2 ? base.id : build.id, planID: plan.id
            )
        }
        return Season(plan: plan, macro: macro, base: base, build: build, weeks: weeks)
    }

    private func makeViewModel(_ seasons: [Season]) async throws -> (InMemoryStore, MonthCalendarViewModel) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, goalStore: store, trainingPlanStore: store
        )
        for season in seasons {
            try await store.insertTrainingPlan(season.plan, cycles: season.all, plannedActivities: [])
        }
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC")
        try await store.save(athlete)
        let model = TrainingModel(stores: stores, athlete: athlete)
        let viewModel = MonthCalendarViewModel(model: model, today: today)
        await viewModel.load(asOf: today)
        return (store, viewModel)
    }

    private func undoManager(for viewModel: MonthCalendarViewModel) -> UndoManager {
        let manager = UndoManager()
        // No run loop closes the groups here.
        manager.groupsByEvent = false
        viewModel.undoManager = manager
        let today = self.today
        viewModel.now = { today }
        undoManagers.append(manager)
        return manager
    }

    /// Undoes or redoes, and waits for the change it starts.
    private func settle(_ viewModel: MonthCalendarViewModel, _ action: () -> Void) async {
        action()
        await viewModel.lastChange?.value
    }

    private func editor(_ viewModel: MonthCalendarViewModel, _ id: UUID) async throws -> MonthCalendarViewModel.CycleEdit {
        await viewModel.select(cycleID: id)
        await viewModel.openCycleEditor(id: id)
        return try #require(viewModel.cycleEdit(id: id))
    }

    private func stored(_ store: InMemoryStore, _ id: UUID) async throws -> TrainingCycle {
        try #require(try await store.cycle(id: id))
    }

    @Test("The plan in use is shown with its cycles as an outline, named without the macro's name")
    func outline() async throws {
        let draft = season("Autumn", status: .draft)
        let live = season()
        let (_, viewModel) = try await makeViewModel([draft, live])

        #expect(viewModel.shownPlanID == live.plan.id)
        let outline = viewModel.cycleOutline()
        #expect(outline.map(\.name) == ["Spring", "Meso 1", "Week 1", "Week 2", "Meso 2", "Week 3", "Week 4"])
        #expect(outline.map(\.depth) == [0, 1, 2, 2, 1, 2, 2])
        #expect(viewModel.cycleOutline(collapsed: [live.base.id]).map(\.name) == ["Spring", "Meso 1", "Meso 2", "Week 3", "Week 4"])

        await viewModel.select(trainingPlanID: draft.plan.id)
        #expect(viewModel.cycleOutline().first?.name == "Autumn")
    }

    @Test("Each week has the micro-cycles of the plan in use over its days, labelled where they start")
    func band() async throws {
        let (_, viewModel) = try await makeViewModel([season(), season("Autumn", status: .draft)])

        let weeks = viewModel.weeks(asOf: today)
        // The grid starts on Monday 30 October; the season on Wednesday 1 November.
        let first = try #require(weeks.first)
        #expect(first.cycles.map(\.column) == [2])
        #expect(first.cycles.map(\.days) == [5])
        #expect(first.cycles.first?.label == "Base · Week 1 · Build")
        let second = weeks[1]
        #expect(second.cycles.map(\.column) == [0, 2])
        #expect(second.cycles.map(\.days) == [2, 5])
        #expect(second.cycles.map(\.label) == [nil, "Base · Week 2 · Recovery"])
    }

    @Test("A change of name, phase and load is saved at once, and undone and redone")
    func edits() async throws {
        let live = season()
        let (store, viewModel) = try await makeViewModel([live])
        let undo = undoManager(for: viewModel)
        let week = live.weeks[0]
        let edit = try await editor(viewModel, week.id)

        edit.draft.name = "  Easy start "
        edit.draft.phase = .conditioning
        edit.draft.loadRole = .recovery
        #expect(await viewModel.save(edit, asOf: today))

        var changed = try await stored(store, week.id)
        #expect(changed.name == "Easy start")
        #expect(changed.phase == .conditioning)
        #expect(changed.loadRole == .recovery)
        #expect(undo.undoActionName == "Change Cycle")

        await settle(viewModel) { undo.undo() }
        #expect(try await stored(store, week.id) == week)
        await settle(viewModel) { undo.redo() }
        changed = try await stored(store, week.id)
        #expect(changed.name == "Easy start")
        #expect(viewModel.selectedCycleID == week.id)
    }

    @Test("A cycle without a name keeps it, and says so, while the rest is saved")
    func emptyName() async throws {
        let live = season()
        let (store, viewModel) = try await makeViewModel([live])
        let edit = try await editor(viewModel, live.weeks[0].id)

        edit.draft.name = " "
        edit.draft.phase = .peak
        #expect(await viewModel.save(edit, asOf: today))

        let changed = try await stored(store, live.weeks[0].id)
        #expect(changed.name == "Spring Week 1")
        #expect(changed.phase == .peak)
        #expect(edit.problems == ["A cycle needs a name."])
    }

    @Test("A meso-cycle's new phase goes to the micro-cycles that had its old one")
    func mesoPhase() async throws {
        var live = season()
        live.weeks[1].phase = .recovery
        let (store, viewModel) = try await makeViewModel([live])
        let edit = try await editor(viewModel, live.base.id)
        #expect(edit.lengthRange == nil)

        edit.draft.phase = .structural
        #expect(await viewModel.save(edit, asOf: today))

        #expect(try await stored(store, live.base.id).phase == .structural)
        #expect(try await stored(store, live.weeks[0].id).phase == .structural)
        #expect(try await stored(store, live.weeks[1].id).phase == .recovery)
        #expect(try await stored(store, live.weeks[2].id).phase == .build)
    }

    @Test("A longer micro-cycle takes days from the next, across meso-cycles, and the season's end stays")
    func lengthAcrossMesocycles() async throws {
        let live = season()
        let (store, viewModel) = try await makeViewModel([live])
        let undo = undoManager(for: viewModel)
        let workout = StructuredWorkout(name: "Steady", sport: .running, blocks: [])
        try await store.upsert([workout])
        let planned = PlannedActivity(workoutID: workout.id, date: day(15), cycleID: live.weeks[2].id, planID: live.plan.id)
        try await store.upsert([planned])
        let edit = try await editor(viewModel, live.weeks[1].id)
        #expect(edit.lengthRange == 1...13)

        edit.draft.lengthInDays = 10
        #expect(await viewModel.save(edit, asOf: today))

        #expect(try await stored(store, live.weeks[1].id).dateRange == days(7, 16))
        #expect(try await stored(store, live.weeks[2].id).dateRange == days(17, 20))
        #expect(try await stored(store, live.base.id).dateRange == days(0, 16))
        #expect(try await stored(store, live.build.id).dateRange == days(17, 27))
        #expect(try await stored(store, live.macro.id).dateRange == days(0, 27))
        #expect(try await stored(store, live.weeks[3].id) == live.weeks[3])
        // The planned workout keeps its day, and now belongs to the longer micro-cycle.
        var moved = try #require(try await store.plan(id: planned.id))
        #expect(moved.date == day(15))
        #expect(moved.cycleID == live.weeks[1].id)

        await settle(viewModel) { undo.undo() }
        for cycle in live.all {
            #expect(try await stored(store, cycle.id) == cycle)
        }
        moved = try #require(try await store.plan(id: planned.id))
        #expect(moved.cycleID == live.weeks[2].id)
    }

    @Test("A shorter micro-cycle gives days to the next")
    func shorter() async throws {
        let live = season()
        let (store, viewModel) = try await makeViewModel([live])
        let edit = try await editor(viewModel, live.weeks[1].id)

        edit.draft.lengthInDays = 4
        #expect(await viewModel.save(edit, asOf: today))

        #expect(try await stored(store, live.weeks[1].id).dateRange == days(7, 10))
        #expect(try await stored(store, live.weeks[2].id).dateRange == days(11, 20))
        #expect(try await stored(store, live.base.id).dateRange == days(0, 10))
        #expect(try await stored(store, live.build.id).dateRange == days(11, 27))
        #expect(edit.draft.lengthInDays == 4)
    }

    @Test("The last micro-cycle's length can't be changed, so the season's end stays")
    func lastMicrocycle() async throws {
        let live = season()
        let (_, viewModel) = try await makeViewModel([live])

        let edit = try await editor(viewModel, live.weeks[3].id)

        #expect(edit.lengthRange == nil)
        #expect(edit.breadcrumb == "Spring › Meso 2 › Week 4")
    }

    @Test("A cycle changed elsewhere isn't overwritten, by a save or an undo")
    func changedElsewhere() async throws {
        let live = season()
        let (store, viewModel) = try await makeViewModel([live])
        let undo = undoManager(for: viewModel)
        let edit = try await editor(viewModel, live.weeks[0].id)
        var other = live.weeks[0]
        other.name = "From the iPhone"
        try await store.upsert([other])

        edit.draft.phase = .peak
        #expect(await !viewModel.save(edit, asOf: today))
        #expect(try await stored(store, other.id) == other)
        #expect(viewModel.errorMessage == "The cycle changed elsewhere, so your change wasn't saved.")

        let fresh = try await editor(viewModel, other.id)
        fresh.draft.phase = .peak
        #expect(await viewModel.save(fresh, asOf: today))
        var again = try await stored(store, other.id)
        again.name = "Again"
        try await store.upsert([again])

        await settle(viewModel) { undo.undo() }
        #expect(try await stored(store, other.id) == again)
        #expect(viewModel.errorMessage?.contains("changed since") == true)
    }

    @Test("A plan is renamed, and the new name undone")
    func rename() async throws {
        let live = season()
        let (store, viewModel) = try await makeViewModel([live])
        let undo = undoManager(for: viewModel)

        #expect(await !viewModel.rename(trainingPlanID: live.plan.id, from: "Spring", to: "  ", asOf: today))
        #expect(await viewModel.rename(trainingPlanID: live.plan.id, from: "Spring", to: "Marathon", asOf: today))
        #expect(viewModel.seasonPlans.entry(id: live.plan.id)?.plan.name == "Marathon")

        await settle(viewModel) { undo.undo() }
        #expect(try await store.trainingPlan(id: live.plan.id)?.name == "Spring")
        await settle(viewModel) { undo.redo() }
        #expect(try await store.trainingPlan(id: live.plan.id)?.name == "Marathon")
    }

    @Test("Activating another plan puts its cycles in the calendar")
    func activate() async throws {
        let live = season()
        let draft = season("Autumn", status: .draft)
        let (_, viewModel) = try await makeViewModel([live, draft])

        await viewModel.activate(trainingPlanID: draft.plan.id)

        #expect(viewModel.seasonPlans.activeEntry?.id == draft.plan.id)
        #expect(viewModel.weeks(asOf: today)[0].cycles.first?.cycleID == draft.weeks[0].id)
        #expect(viewModel.errorMessage == nil)
    }

    @Test("A copy of a plan is selected")
    func duplicate() async throws {
        let live = season()
        let (_, viewModel) = try await makeViewModel([live])

        await viewModel.duplicate(trainingPlanID: live.plan.id)

        let copy = try #require(viewModel.seasonPlans.entries.first { $0.plan.name == "Spring copy" })
        #expect(viewModel.selectedPlanID == copy.id)
        #expect(viewModel.cycleOutline().count == 7)
    }

    @Test("Only a plan that isn't in use is deleted, after asking, and the undo history goes with it")
    func delete() async throws {
        let live = season()
        let draft = season("Autumn", status: .draft)
        let (store, viewModel) = try await makeViewModel([live, draft])
        let undo = undoManager(for: viewModel)

        viewModel.askToDelete(trainingPlanID: live.plan.id)
        #expect(viewModel.planToDelete == nil)

        #expect(await viewModel.rename(trainingPlanID: draft.plan.id, from: "Autumn", to: "Winter", asOf: today))
        await viewModel.select(trainingPlanID: draft.plan.id)
        await viewModel.deleteSelected(asOf: today)
        #expect(viewModel.planToDelete?.id == draft.plan.id)
        #expect(try await store.trainingPlan(id: draft.plan.id) != nil)

        await viewModel.delete(trainingPlanID: draft.plan.id)

        #expect(try await store.trainingPlan(id: draft.plan.id) == nil)
        #expect(try await store.cycle(id: draft.weeks[0].id) == nil)
        #expect(viewModel.selectedPlanID == nil)
        #expect(viewModel.shownPlanID == live.plan.id)
        #expect(!undo.canUndo)
    }
}
