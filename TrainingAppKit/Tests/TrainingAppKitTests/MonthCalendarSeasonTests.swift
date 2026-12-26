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

    @Test("A selected meso- or micro-cycle has its days selected in the calendar and marked in the graphs")
    func selectedCycleDays() async throws {
        let live = season()
        let (_, viewModel) = try await makeViewModel([live])
        viewModel.select(days: [day(20)])

        await viewModel.select(cycleID: live.base.id)

        #expect(viewModel.selectedDays.isEmpty)
        #expect(viewModel.isSelected(day: day(0)))
        #expect(viewModel.isSelected(day: day(13)))
        #expect(!viewModel.isSelected(day: day(14)))
        #expect(!viewModel.isSelected(day: day(20)))
        #expect(viewModel.dayMarks(in: days(-7, 34)).map(\.days) == [days(0, 13)])
        // Cut off where the graphs begin.
        #expect(viewModel.dayMarks(in: days(10, 34)).map(\.days) == [days(10, 13)])

        await viewModel.select(cycleID: live.weeks[2].id)

        #expect(viewModel.dayMarks(in: days(-7, 34)).map(\.days) == [days(14, 20)])
        let shown = viewModel.weeks(asOf: today).flatMap(\.days).map(\.date).filter { viewModel.isSelected(day: $0) }
        #expect(shown == (14...20).map(day))

        viewModel.deselect()

        #expect(!viewModel.isSelected(day: day(14)))
        #expect(viewModel.dayMarks(in: days(-7, 34)).isEmpty)
    }

    @Test("Shift and Command go on from the days of a selected cycle")
    func changeCycleDays() async throws {
        let live = season()
        let (_, viewModel) = try await makeViewModel([live])

        await viewModel.select(cycleID: live.weeks[1].id)
        viewModel.select(days: [day(15)], mode: .extend)

        #expect(viewModel.selectedCycleID == nil)
        #expect(viewModel.selectedDays == Set((7...15).map(day)))

        await viewModel.select(cycleID: live.weeks[1].id)
        viewModel.select(days: [day(8)], mode: .toggle)

        #expect(viewModel.selectedDays == Set([7, 9, 10, 11, 12, 13].map(day)))

        await viewModel.select(cycleID: live.weeks[1].id)
        viewModel.select(days: [day(2)])

        #expect(viewModel.selectedDays == [day(2)])
    }

    @Test("The plan in use is shown by phase, meso-cycle and micro-cycle, named without the macro's name")
    func outline() async throws {
        let draft = season("Autumn", status: .draft)
        let live = season()
        let (_, viewModel) = try await makeViewModel([draft, live])

        #expect(viewModel.shownPlanID == live.plan.id)
        let outline = viewModel.phaseOutline()
        #expect(outline.map(\.phase) == [.base, .build])
        #expect(outline.map(\.dateRange) == [days(0, 13), days(14, 27)])
        #expect(outline.flatMap(\.cycles).map(\.name) == ["Meso 1", "Meso 2"])
        #expect(outline.flatMap(\.cycles).flatMap(\.children).map(\.name) == ["Week 1", "Week 2", "Week 3", "Week 4"])

        await viewModel.select(trainingPlanID: draft.plan.id)
        #expect(viewModel.phaseOutline().first?.id == draft.base.id)
    }

    @Test("Meso-cycles of one phase that follow each other make one phase")
    func onePhase() async throws {
        var live = season()
        live.build.phase = .base
        let (_, viewModel) = try await makeViewModel([live])

        let outline = viewModel.phaseOutline()
        #expect(outline.count == 1)
        #expect(outline.first?.dateRange == days(0, 27))
        #expect(outline.first?.cycles.map(\.id) == [live.base.id, live.build.id])
    }

    @Test("A micro-cycle is a week only when it has seven days")
    func weekOrMicro() async throws {
        var live = season()
        live.weeks[0].dateRange = days(0, 4)
        live.weeks[1].dateRange = days(5, 13)
        live.weeks[2].name = "Spring Micro 3"
        live.weeks[3].name = "Taper week"
        let (_, viewModel) = try await makeViewModel([live])

        let names = viewModel.phaseOutline().flatMap(\.cycles).flatMap(\.children).map(\.name)
        #expect(names == ["Micro 1", "Micro 2", "Week 3", "Taper week"])
        let edit = try await editor(viewModel, live.weeks[0].id)
        #expect(edit.breadcrumb == "Spring › Meso 1 › Micro 1")
    }

    @Test("A phase or cycle has what is planned in it, and what was done when its plan is in use")
    func figures() async throws {
        let live = season()
        let draft = season("Autumn", status: .draft)
        let (store, viewModel) = try await makeViewModel([live, draft])
        let workout = StructuredWorkout(name: "Steady", sport: .running, blocks: [])
        try await store.upsert([workout])
        // Late on the last day of the first phase, and in the second.
        try await store.upsert([
            PlannedActivity(workoutID: workout.id, date: day(13).addingTimeInterval(20 * 3600), planID: live.plan.id),
            PlannedActivity(workoutID: workout.id, date: day(15), planID: live.plan.id)
        ])
        let activity = Activity(source: .manual, sport: .running, start: day(2), duration: 3600, distanceMeters: 10_000)
        try await store.upsert([activity])
        await viewModel.load(asOf: today)

        let base = viewModel.figures(in: live.base.dateRange)
        #expect(base.planned.count == 1)
        #expect(base.done?.count == 1)
        #expect(base.done?.duration == 3600)
        #expect(base.done?.distanceMeters == 10_000)
        #expect(viewModel.figures(in: live.macro.dateRange).planned.count == 2)
        #expect(viewModel.isCurrent(live.base.dateRange, asOf: today))
        #expect(!viewModel.isCurrent(live.build.dateRange, asOf: today))

        await viewModel.select(trainingPlanID: draft.plan.id)
        #expect(viewModel.figures(in: draft.base.dateRange).done == nil)
        #expect(!viewModel.isCurrent(draft.base.dateRange, asOf: today))
    }

    @Test("The filter leaves out archived, cancelled and finished plans")
    func filter() async throws {
        let live = season()
        let draft = season("Autumn", status: .draft)
        let old = season("Old", status: .archived)
        let dropped = season("Dropped", status: .cancelled)
        let (store, viewModel) = try await makeViewModel([live, draft, old, dropped])
        let workout = StructuredWorkout(name: "Steady", sport: .running, blocks: [])
        try await store.upsert([workout])
        try await store.upsert([PlannedActivity(workoutID: workout.id, date: day(20), planID: draft.plan.id)])
        await viewModel.load(asOf: today)

        #expect(viewModel.listedPlans(currentOnly: false, asOf: today).count == 4)
        #expect(Set(viewModel.listedPlans(currentOnly: true, asOf: today).map(\.id)) == [live.plan.id, draft.plan.id])
        // The draft's last workout is past.
        #expect(viewModel.listedPlans(currentOnly: true, asOf: day(40)).map(\.id) == [live.plan.id])

        await viewModel.select(trainingPlanID: old.plan.id)
        await viewModel.showListedPlan(currentOnly: true, asOf: today)
        #expect(viewModel.shownPlanID == live.plan.id)
        #expect(viewModel.selectedPlanID == nil)
    }

    @Test("The sidebar's figures are written short")
    func compactFigures() {
        let text = MonthCalendarFormat.compactFigures(
            duration: 3 * 3600 + 5 * 60, distanceMeters: 18_200, distanceSystem: .metric
        )
        #expect(text == "3h05 · 18 km")
        let parts = MonthCalendarFormat.compactFigureParts(duration: 3600, distanceMeters: 10_000, distanceSystem: .metric)
        #expect(parts == ["1h00", "10 km"])
        #expect(MonthCalendarFormat.compactFigures(duration: 2700, distanceMeters: 0) == "45 min")
        #expect(MonthCalendarFormat.compactFigures(duration: 0, distanceMeters: 0).isEmpty)
        // A distance that rounds to nothing is left out.
        #expect(MonthCalendarFormat.compactFigures(duration: 600, distanceMeters: 300, distanceSystem: .metric) == "10 min")
    }

    @Test("Each week has the micro-cycles of the plan in use over its days, labelled where they start")
    func band() async throws {
        let (_, viewModel) = try await makeViewModel([season(), season("Autumn", status: .draft)])

        let weeks = viewModel.weeks(asOf: today)
        // The grid starts on Monday 30 October; the season on Wednesday 1 November.
        let first = try #require(weeks.first)
        #expect(first.cycles.map(\.column) == [2])
        #expect(first.cycles.map(\.days) == [5])
        #expect(first.cycles.first?.label == "Base · Week 1")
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

    @Test("A cycle's notes are saved trimmed, also with another change, and undone (KIT-38)")
    func notes() async throws {
        let live = season()
        let (store, viewModel) = try await makeViewModel([live])
        let undo = undoManager(for: viewModel)
        let week = live.weeks[0]
        let edit = try await editor(viewModel, week.id)

        edit.draft.notes = "  Hills this week\n"
        edit.draft.phase = .conditioning
        #expect(await viewModel.save(edit, asOf: today))

        #expect(try await stored(store, week.id).notes == "Hills this week")
        await settle(viewModel) { undo.undo() }
        #expect(try await stored(store, week.id) == week)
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

    @Test("A new plan is an empty draft, selected with the cursor in its name")
    func newPlan() async throws {
        let live = season()
        let (store, viewModel) = try await makeViewModel([live])

        await viewModel.newTrainingPlan()

        let id = try #require(viewModel.selectedPlanID)
        let stored = try #require(try await store.trainingPlan(id: id))
        #expect(stored.name == "New Plan")
        #expect(stored.status == .draft)
        #expect(viewModel.newItemID == id)
        #expect(viewModel.shownPlanID == id)
        #expect(viewModel.phaseOutline().isEmpty)
        #expect(viewModel.seasonPlans.activeEntry?.id == live.plan.id)
        #expect(viewModel.listedPlans(currentOnly: true, asOf: today).contains { $0.id == id })
    }

    @Test("A plan made by planning a workout, and its count, show in the sidebar without a reload")
    func countsFollowPlanning() async throws {
        let live = season()
        let (_, viewModel) = try await makeViewModel([live])
        let workout = StructuredWorkout(name: "Steady", sport: .running, blocks: [])
        try await viewModel.model.add(workout, asOf: today)
        try await viewModel.model.add(PlannedActivity(workoutID: workout.id, date: day(20)), asOf: today)
        await viewModel.refreshGraph(asOf: today)

        #expect(viewModel.seasonPlans.entry(id: live.plan.id)?.workoutCount == 1)
        #expect(viewModel.figures(in: live.build.dateRange).planned.count == 1)
    }

    @Test("A shown plan that leaves the filtered list gives way, unless it is still selected")
    func archivedPlanGivesWay() async throws {
        let live = season()
        let draft = season("Autumn", status: .draft)
        let (_, viewModel) = try await makeViewModel([live, draft])
        await viewModel.select(trainingPlanID: draft.plan.id)
        await viewModel.archive(trainingPlanID: draft.plan.id)

        await viewModel.showListedPlan(currentOnly: true, keepingSelection: true, asOf: today)
        #expect(viewModel.shownPlanID == draft.plan.id)

        viewModel.deselect()
        await viewModel.showListedPlan(currentOnly: true, keepingSelection: true, asOf: today)
        #expect(viewModel.shownPlanID == live.plan.id)
        #expect(viewModel.phaseOutline().first?.id == live.base.id)
    }

    @Test("Planned figures that are forecasts are known as such, and done ones aren't")
    func estimatedFigures() async throws {
        let live = season()
        let (store, viewModel) = try await makeViewModel([live])
        // Its time is set by the step, so only its distance would be a forecast: from the athlete's paces.
        let workout = StructuredWorkout(
            name: "Steady", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1800), target: .heartRateZone(2))])]
        )
        try await store.upsert([workout])
        try await store.upsert([PlannedActivity(workoutID: workout.id, date: day(20), planID: live.plan.id)])
        try await store.upsert([Activity(source: .manual, sport: .running, start: day(2), duration: 3600)])
        await viewModel.load(asOf: today)

        let figures = viewModel.figures(in: live.macro.dateRange)
        #expect(figures.planned.isEstimated)
        #expect(figures.done?.isEstimated == false)
    }

    @Test("A race's countdown is what is left, and a past one's its date")
    func countdown() async throws {
        let (_, viewModel) = try await makeViewModel([season()])
        let coming = Race(name: "Spring", date: day(20), priority: .primary, distanceMeters: 10_000)
        let past = Race(name: "Winter", date: day(1), priority: .primary, distanceMeters: 10_000)

        #expect(viewModel.countdown(to: coming, asOf: today) == "in 7 days")
        #expect(!viewModel.countdown(to: past, asOf: today).contains("·"))
        #expect(viewModel.timing(of: coming, asOf: today).hasSuffix(" · in 7 days"))
    }

    @Test("Asking to archive a plan changes nothing until it is confirmed")
    func askToArchive() async throws {
        let live = season()
        let (store, viewModel) = try await makeViewModel([live])

        viewModel.askToArchive(trainingPlanID: UUID())
        #expect(viewModel.planToArchive == nil)

        viewModel.askToArchive(trainingPlanID: live.plan.id)

        let pending = try #require(viewModel.planToArchive)
        #expect(pending.id == live.plan.id)
        #expect(try await store.trainingPlan(id: live.plan.id)?.status == .active)
        #expect(PlanText.archiveMessage(for: pending).contains("Apple Watch"))

        await viewModel.archive(trainingPlanID: live.plan.id)
        viewModel.planToArchive = nil
        viewModel.askToArchive(trainingPlanID: live.plan.id)

        #expect(viewModel.planToArchive == nil)
        let archived = try #require(viewModel.seasonPlans.entry(id: live.plan.id))
        #expect(!PlanText.archiveMessage(for: archived).contains("Apple Watch"))
    }

    @Test("A copy of a plan is selected")
    func duplicate() async throws {
        let live = season()
        let (_, viewModel) = try await makeViewModel([live])

        await viewModel.duplicate(trainingPlanID: live.plan.id)

        let copy = try #require(viewModel.seasonPlans.entries.first { $0.plan.name == "Spring copy" })
        #expect(viewModel.selectedPlanID == copy.id)
        #expect(viewModel.phaseOutline().flatMap(\.cycles).flatMap(\.children).count == 4)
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
