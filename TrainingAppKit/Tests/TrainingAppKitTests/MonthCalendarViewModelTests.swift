import CoreData
import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("MonthCalendarViewModel (MAC-101)")
struct MonthCalendarViewModelTests {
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

    private let steady = StructuredWorkout(
        name: "Steady", sport: .running,
        blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(3600), target: .heartRateZone(2))])]
    )

    private func makeViewModel(
        plans: [PlannedActivity], activities: [Activity] = []
    ) async throws -> (InMemoryStore, MonthCalendarViewModel) {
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

    private func plan(_ offset: Int, completedBy activityID: UUID? = nil, load: Double? = nil) -> PlannedActivity {
        PlannedActivity(workoutID: steady.id, date: day(offset), expectedLoadOverride: load, completedActivityID: activityID)
    }

    private func entries(_ viewModel: MonthCalendarViewModel) -> [MonthCalendarViewModel.Entry] {
        viewModel.weeks(asOf: today).flatMap(\.days).flatMap(\.entries)
    }

    @Test("The graph covers the grid and two weeks either side, with performed load behind and planned load ahead")
    func graph() async throws {
        let activity = Activity(source: .manual, sport: .running, start: day(-2), duration: 1800, perceivedExertion: 5)
        let (_, viewModel) = try await makeViewModel(plans: [plan(-3, load: 50), plan(2, load: 70)], activities: [activity])
        let graph = try #require(viewModel.graph)
        let range = viewModel.graphRange()

        #expect(graph.days == range)
        let grid = viewModel.gridRange()
        #expect(viewModel.calendar.dateComponents([.day], from: range.lowerBound, to: grid.lowerBound).day == 14)
        #expect(viewModel.calendar.dateComponents([.day], from: grid.upperBound, to: range.upperBound).day == 14)
        // Figures from the first workout or plan to the end of the graph.
        #expect(graph.metrics.last?.day == viewModel.calendar.startOfDay(for: range.upperBound))
        #expect(graph.metrics.allSatisfy { range.contains($0.day) })
        // One mark per week from the first day: five rows and two weeks either side.
        #expect(graph.weekStarts.count == 9)
        #expect(graph.weekStarts.first == range.lowerBound)
        // Each axis holds its own figures.
        #expect(graph.loadTop > 70)
        #expect(graph.metrics.allSatisfy { $0.ctl <= graph.trainingTop && $0.atl <= graph.trainingTop })
        #expect(graph.trainingTop < graph.loadTop)
        #expect(graph.metrics.allSatisfy { graph.formDomain.contains($0.tsb) })
        #expect(graph.loads.actual.count == 1)
        // The missed plan is no bar; the one to come is.
        #expect(graph.loads.planned.map(\.day) == [viewModel.calendar.startOfDay(for: day(2))])
        #expect(graph.current?.day == viewModel.calendar.startOfDay(for: today))
        #expect(graph.currentWeek?.contains(today) == true)
        #expect(graph.incompleteFrom == nil)
        #expect(graph.incompleteRange == nil)
        #expect(graph.hasHistory)
        #expect(viewModel.graphNote == nil)
        #expect(viewModel.graphFiguresDate == nil)
    }

    @Test("Monotony has zones up to TrainingKit's limit, and its line breaks where a week has none")
    func monotony() async throws {
        #expect(MonotonyZone(monotony: 1) == .varied)
        #expect(MonotonyZone(monotony: 1.8) == .even)
        #expect(MonotonyZone(monotony: 2.4) == .monotonous)
        #expect(MonotonyZone.monotonousFrom == PlanGuardrails().maxMonotony)

        let activity = Activity(source: .manual, sport: .running, start: day(-20), duration: 1800, perceivedExertion: 5)
        let (_, viewModel) = try await makeViewModel(plans: [], activities: [activity])
        let graph = try #require(viewModel.graph)
        let points = graph.monotonyPoints

        // Weeks of rest alone have no figure; the week with the run has one.
        #expect(!points.isEmpty)
        #expect(points.count < graph.metrics.count)
        #expect(points.allSatisfy { $0.monotony.isFinite })
        #expect(points.allSatisfy { !$0.isProjected })
        #expect(graph.monotonyTop >= 3 && graph.monotonyTop <= 6)
    }

    @Test("Workouts and plans in the weeks around the grid are in the graph, not in the calendar")
    func graphMargin() async throws {
        // The grid runs from 30 October to 3 December 2023; today is 14 November.
        let before = Activity(source: .manual, sport: .running, start: day(-20), duration: 1800, perceivedExertion: 5)
        let (_, viewModel) = try await makeViewModel(plans: [plan(25, load: 70)], activities: [before])

        #expect(entries(viewModel).isEmpty)
        #expect(viewModel.graph?.loads.actual.map(\.day) == [viewModel.calendar.startOfDay(for: day(-20))])
        #expect(viewModel.graph?.loads.planned.map(\.day) == [viewModel.calendar.startOfDay(for: day(25))])
    }

    @Test("The graph is incomplete from the earliest plan done and not uploaded")
    func graphIncomplete() async throws {
        let activity = Activity(source: .manual, sport: .running, start: day(-5), duration: 1800)
        let (_, viewModel) = try await makeViewModel(
            plans: [plan(-1, completedBy: UUID()), plan(-3, completedBy: UUID())], activities: [activity]
        )
        let graph = try #require(viewModel.graph)
        let from = viewModel.calendar.startOfDay(for: day(-3))

        #expect(graph.incompleteFrom == from)
        #expect(graph.notUploadedCount == 2)
        #expect(graph.incompleteRange?.lowerBound == from)
        #expect(viewModel.graphNote?.contains("2 workouts not uploaded") == true)
    }

    @Test("A workout not uploaded before the shown month still marks the whole graph")
    func graphIncompleteEarlier() async throws {
        let activity = Activity(source: .manual, sport: .running, start: day(-5), duration: 1800)
        let (_, viewModel) = try await makeViewModel(plans: [plan(-60, completedBy: UUID())], activities: [activity])
        let graph = try #require(viewModel.graph)

        #expect(entries(viewModel).count == 1)
        #expect(graph.incompleteRange?.lowerBound == graph.days.lowerBound)
        #expect(viewModel.graphNote?.contains("1 workout not uploaded") == true)
    }

    @Test("A month ahead has no current figures or week, and without workouts the graph says so")
    func graphAhead() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [])
        #expect(viewModel.graph?.hasHistory == false)
        #expect(viewModel.graphNote?.contains("upload") == true)

        await viewModel.showMonth(offset: 3, asOf: today)
        #expect(viewModel.graph?.current == nil)
        #expect(viewModel.graph?.currentWeek == nil)
    }

    @Test("A month long past says which day its figures are of")
    func graphPast() async throws {
        let activity = Activity(source: .manual, sport: .running, start: day(-100), duration: 1800, perceivedExertion: 5)
        let (_, viewModel) = try await makeViewModel(plans: [], activities: [activity])

        await viewModel.showMonth(offset: -3, asOf: today)

        let graph = try #require(viewModel.graph)
        #expect(graph.current?.day == viewModel.calendar.startOfDay(for: graph.days.upperBound))
        #expect(viewModel.graphFiguresDate?.contains("2023") == true)
    }

    @Test("A monotony point alone in its run is drawn as a dot")
    func loneMonotonyPoints() {
        func point(_ offset: Int, run: Int) -> FitnessGraph.MonotonyPoint {
            FitnessGraph.MonotonyPoint(day: day(offset), monotony: 1, isProjected: false, run: run)
        }
        let points = [point(0, run: 1), point(1, run: 1), point(3, run: 2), point(5, run: 3), point(6, run: 3)]

        #expect(FitnessGraph.lonePoints(in: points) == [point(3, run: 2)])
        #expect(FitnessGraph.lonePoints(in: []).isEmpty)
    }

    @Test("Moving a plan moves its load in the graph")
    func graphFollowsMoves() async throws {
        let planned = plan(1, load: 60)
        let (_, viewModel) = try await makeViewModel(plans: [planned])

        #expect(await viewModel.move(planID: planned.id, to: day(3), asOf: today))
        #expect(viewModel.graph?.loads.planned.map(\.day) == [viewModel.calendar.startOfDay(for: day(3))])
    }

    @Test("A plan done on a day outside the grid isn't called not uploaded")
    func doneOutsideGrid() async throws {
        // Planned today, done two months ago: the workout is here, just not in these weeks.
        let activity = Activity(source: .manual, sport: .running, start: day(-60), duration: 1800)
        let (_, viewModel) = try await makeViewModel(plans: [plan(0, completedBy: activity.id)], activities: [activity])

        #expect(entries(viewModel).isEmpty)
        #expect(viewModel.weeks(asOf: today).allSatisfy { !$0.isIncomplete })
    }

    @Test("The inspector on a plan shows its expected load and steps")
    func plannedDetails() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [plan(1, load: 70)])
        let entry = try #require(entries(viewModel).first)
        let details = try #require(await viewModel.details(of: entry))

        guard case .planned(let planned) = details.content else { Issue.record("not a plan"); return }
        #expect(planned.detail.summary.load == 70)
        #expect(!planned.detail.summary.isLoadEstimated)
        #expect(!planned.detail.stepCards.isEmpty)
        #expect(!planned.isWorkoutMissing)
        #expect(viewModel.calendar.isDate(details.date, inSameDayAs: day(1)))
    }

    @Test("The inspector on a plan done and not uploaded, or without its workout, says what it has")
    func partialDetails() async throws {
        let done = plan(-1, completedBy: UUID())
        let orphan = PlannedActivity(workoutID: UUID(), date: day(1))
        let (_, viewModel) = try await makeViewModel(plans: [done, orphan])
        let all = entries(viewModel)

        let doneEntry = try #require(all.first { $0.id == done.id })
        let doneDetails = try #require(await viewModel.details(of: doneEntry))
        guard case .planned(let uploadedLater) = doneDetails.content else { Issue.record("not a plan"); return }
        #expect(!uploadedLater.detail.stepCards.isEmpty)

        let orphanEntry = try #require(all.first { $0.id == orphan.id })
        let orphanDetails = try #require(await viewModel.details(of: orphanEntry))
        guard case .planned(let missing) = orphanDetails.content else { Issue.record("not a plan"); return }
        #expect(missing.isWorkoutMissing)
        #expect(missing.detail.stepCards.isEmpty)
        #expect(missing.detail.summary.load == nil)
    }

    @Test("The inspector on a done workout says what it overlaps, what it was joined from and the plan it may have been")
    func doneDetailCards() async throws {
        let first = Activity(source: .manual, sport: .running, start: day(0), duration: 3600)
        let twin = Activity(source: .manual, sport: .running, start: day(0), duration: 3600)
        let (_, viewModel) = try await makeViewModel(plans: [plan(0)], activities: [first, twin])
        let part = JoinedPart(id: UUID(), start: day(0), duration: 1800)
        viewModel.joinedParts = { id in id == first.id ? [part] : [] }
        let entry = try #require(entries(viewModel).first { $0.id == first.id })

        let details = try #require(await viewModel.details(of: entry))

        guard case .completed(let completed) = details.content else { Issue.record("not done"); return }
        #expect(completed.overlap?.otherActivity.id == twin.id)
        #expect(completed.parts == [part])
        #expect(completed.suggestedPlanName == "Steady")
    }

    @Test("A completed workout's figures are written the same for the sheet and the inspector")
    func detailTexts() {
        let activity = Activity(source: .manual, sport: .running, start: day(-1), duration: 1800, perceivedExertion: 5)
        let detail = ActivityDetailViewModel(activity: activity, athlete: .fixture())

        #expect(detail.isLoadEstimated)
        #expect(detail.zoneText(zone: 2).contains("("))
        #expect(detail.polarizedText.contains("moderate-to-high"))
    }

    @Test("The inspector on a completed workout shows its figures and the plan it completes")
    func completedDetails() async throws {
        let activity = Activity(
            source: .manual, sport: .running, start: day(-1), duration: 1800, distanceMeters: 5000, perceivedExertion: 5
        )
        let alone = Activity(source: .manual, sport: .running, start: day(-2), duration: 900)
        let (_, viewModel) = try await makeViewModel(
            plans: [plan(-1, completedBy: activity.id)], activities: [activity, alone]
        )
        for entry in entries(viewModel) {
            let details = try #require(await viewModel.details(of: entry))
            guard case .completed(let completed) = details.content else { Issue.record("not completed"); continue }
            #expect(completed.activity.activity.id == entry.id)
            #expect(completed.plannedName == (entry.id == activity.id ? "Steady" : nil))
            #expect(completed.steps.isEmpty == (entry.id != activity.id))
            #expect(!completed.stepsAreRecorded)
            // The info panel's Steps tab (MAC-112): the plan against what was done.
            #expect((completed.activity.planComparison != nil) == (entry.id == activity.id))
        }
        #expect(entries(viewModel).count == 2)
    }

    @Test("The inspector has nothing for a plan that is gone")
    func goneDetails() async throws {
        let planned = plan(1)
        let (store, viewModel) = try await makeViewModel(plans: [planned])
        let entry = try #require(entries(viewModel).first)
        try await store.deletePlan(id: planned.id)

        #expect(await viewModel.details(of: entry) == nil)
    }

    @Test("A workout is selected until another or none is, and shows only in a month that has it")
    func selection() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [plan(1), plan(2)])
        let first = try #require(entries(viewModel).first)
        #expect(viewModel.selectedEntry(in: viewModel.weeks(asOf: today)) == nil)

        viewModel.select(first)
        #expect(viewModel.selectedEntry(in: viewModel.weeks(asOf: today)) == first)
        #expect(entries(viewModel).filter(viewModel.isSelected).count == 1)

        viewModel.select(first)
        #expect(viewModel.inspectorRequests == 2)

        await viewModel.showMonth(offset: 3, asOf: today)
        #expect(viewModel.selectedEntry(in: viewModel.weeks(asOf: today)) == nil)
        await viewModel.showToday(asOf: today)
        #expect(viewModel.selectedEntry(in: viewModel.weeks(asOf: today)) == first)

        viewModel.deselect()
        #expect(entries(viewModel).filter(viewModel.isSelected).isEmpty)
    }

    @Test("A selected plan stays selected when its completed workout arrives")
    func selectionAfterUpload() async throws {
        let activity = Activity(source: .manual, sport: .running, start: day(-1), duration: 1800)
        let done = plan(-1, completedBy: activity.id)
        let (store, viewModel) = try await makeViewModel(plans: [done])
        viewModel.select(try #require(entries(viewModel).first))

        try await store.upsert([activity])
        await viewModel.load(asOf: today)

        let selected = try #require(viewModel.selectedEntry(in: viewModel.weeks(asOf: today)))
        #expect(selected.status == .completed)
        #expect(selected.id == activity.id)
    }

    @Test("Only a plan not yet done can be edited or deleted")
    func editable() async throws {
        let activity = Activity(source: .manual, sport: .running, start: day(-2), duration: 1800)
        let (_, viewModel) = try await makeViewModel(
            plans: [plan(-3), plan(-1, completedBy: UUID()), plan(1)], activities: [activity]
        )

        #expect(entries(viewModel).map(\.status) == [.missed, .completed, .doneNotUploaded, .planned])
        #expect(entries(viewModel).map(viewModel.canEdit) == [true, false, false, true])
    }

    @Test("A change is saved as it is made, and nothing is when nothing changed")
    func editing() async throws {
        let planned = plan(1)
        let (store, viewModel) = try await makeViewModel(plans: [planned])
        let entry = try #require(entries(viewModel).first)
        viewModel.select(entry)
        await viewModel.openEditor(for: entry)
        let edit = try #require(viewModel.edit(for: entry))
        let before = try #require(try await store.plan(id: planned.id))
        #expect(await viewModel.save(edit, asOf: today))
        #expect(try await store.plan(id: planned.id) == before)

        edit.editor.loadOverride = 90
        #expect(await viewModel.save(edit, asOf: today))
        edit.editor.date = day(3)
        #expect(await viewModel.save(edit, asOf: today))

        let stored = try #require(try await store.plan(id: planned.id))
        #expect(viewModel.calendar.isDate(stored.date, inSameDayAs: day(3)))
        #expect(stored.expectedLoadOverride == 90)
        #expect(!edit.editor.hasUnsavedChanges)
        #expect(viewModel.graph?.loads.planned.map(\.load).contains(90) == true)
        // The editor that agrees with the stored plan stays.
        await viewModel.openEditor(for: try #require(entries(viewModel).first))
        #expect(viewModel.planEdit === edit)
    }

    @Test("A plan changed elsewhere gets a new editor, and the old one's change isn't saved over it")
    func editOutdated() async throws {
        let original = plan(1)
        let (store, viewModel) = try await makeViewModel(plans: [original])
        let entry = try #require(entries(viewModel).first)
        await viewModel.openEditor(for: entry)
        let edit = try #require(viewModel.edit(for: entry))
        var elsewhere = try #require(try await store.plan(id: original.id))
        elsewhere.expectedLoadOverride = 40
        try await store.upsert([elsewhere])
        edit.editor.loadOverride = 90

        #expect(await viewModel.save(edit, asOf: today) == false)

        #expect(try await store.plan(id: original.id) == elsewhere)
        #expect(viewModel.errorMessage?.contains("wasn't saved") == true)
        await viewModel.openEditor(for: entry)
        #expect(viewModel.edit(for: entry)?.editor.loadOverride == 40)
    }

    @Test("A selected plan saved onto a day the calendar doesn't show takes it to that month")
    func saveEditElsewhere() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [plan(1)])
        let entry = try #require(entries(viewModel).first)
        viewModel.select(entry)
        await viewModel.openEditor(for: entry)
        let edit = try #require(viewModel.edit(for: entry))
        edit.editor.date = day(75)

        #expect(await viewModel.save(edit, asOf: today))

        #expect(viewModel.calendar.component(.month, from: viewModel.month) == 1)
        #expect(viewModel.selectedEntry(in: viewModel.weeks(asOf: today))?.planID == entry.planID)
    }

    @Test("Deleting the selected plan removes it and keeps the workout; undo brings it back")
    func delete() async throws {
        let planned = plan(1, load: 60)
        let (store, viewModel) = try await makeViewModel(plans: [planned])
        let undo = undoManager(for: viewModel)
        viewModel.select(try #require(entries(viewModel).first))
        let before = try #require(try await store.plan(id: planned.id))

        await viewModel.deleteSelected(asOf: today)

        #expect(try await store.plan(id: planned.id) == nil)
        #expect(try await store.workouts().contains { $0.id == steady.id })
        #expect(viewModel.selectedEntryID == nil)
        #expect(viewModel.graph?.loads.planned.isEmpty == true)
        #expect(undo.undoActionName == "Delete Workout")

        await settle(viewModel) { undo.undo() }
        #expect(try await store.plan(id: planned.id) == before)
        #expect(entries(viewModel).count == 1)

        await settle(viewModel) { undo.redo() }
        #expect(try await store.plan(id: planned.id) == nil)
        #expect(try await store.workouts().contains { $0.id == steady.id })
    }

    @Test("A plan done in the meantime isn't deleted")
    func deleteDone() async throws {
        var planned = plan(1)
        let (store, viewModel) = try await makeViewModel(plans: [planned])
        planned.completedActivityID = UUID()
        try await store.upsert([planned])

        #expect(await viewModel.delete(planID: planned.id, asOf: today) == false)
        #expect(try await store.plan(id: planned.id) != nil)
    }

    @Test("A copy of a planned workout keeps its notes (KIT-37)")
    func copyKeepsNotes() async throws {
        var planned = plan(1)
        planned.notes = "Drive up first"
        let (store, viewModel) = try await makeViewModel(plans: [planned])
        await viewModel.copy(planID: planned.id, to: day(5), asOf: today)
        let plans = try await store.plans(in: day(-30)...day(60))
        #expect(plans.map(\.notes) == ["Drive up first", "Drive up first"])
    }

    @Test("A move and a copy can be undone and redone")
    func undoMove() async throws {
        let planned = plan(1)
        let (store, viewModel) = try await makeViewModel(plans: [planned])
        let undo = undoManager(for: viewModel)
        let before = try #require(try await store.plan(id: planned.id))
        await viewModel.move(planID: planned.id, to: day(3), asOf: today)
        await viewModel.copy(planID: planned.id, to: day(5), asOf: today)

        await settle(viewModel) { undo.undo() }
        #expect(try await store.plans(in: day(-30)...day(60)).count == 1)
        #expect(try await store.workouts().contains { $0.id == steady.id })
        await settle(viewModel) { undo.undo() }
        #expect(try await store.plan(id: planned.id) == before)
        await settle(viewModel) { undo.redo() }
        await settle(viewModel) { undo.redo() }
        #expect(try await store.plans(in: day(-30)...day(60)).count == 2)
    }

    @Test("Undoing a change of parameters brings back the workout as it was")
    func undoParameters() async throws {
        let (store, viewModel) = try await makeViewModel(plans: [])
        let undo = undoManager(for: viewModel)
        await viewModel.plan(templateID: BuiltInWorkoutTemplates.easyRun.id, on: day(2), asOf: today)
        let entry = try #require(entries(viewModel).first)
        let planID = try #require(entry.planID)
        let original = try #require(viewModel.workout(ofPlan: planID))
        await viewModel.openEditor(for: entry)
        let edit = try #require(viewModel.edit(for: entry))
        let parameter = try #require(edit.editor.editableParameters.first)
        edit.editor.setParameterValue(parameter.sliderRange.upperBound, forKey: parameter.key)
        #expect(await viewModel.save(edit, asOf: today))
        let changed = try #require(viewModel.workout(ofPlan: planID))
        #expect(changed.id != original.id)

        await settle(viewModel) { undo.undo() }
        #expect(viewModel.workout(ofPlan: planID) == original)
        #expect(try await store.workouts().contains { $0.id == changed.id } == false)

        await settle(viewModel) { undo.redo() }
        #expect(viewModel.workout(ofPlan: planID) == changed)
    }

    @Test("An undo never overwrites a change made elsewhere since")
    func undoOutdated() async throws {
        let planned = plan(1)
        let (store, viewModel) = try await makeViewModel(plans: [planned])
        let undo = undoManager(for: viewModel)
        await viewModel.move(planID: planned.id, to: day(3), asOf: today)
        var elsewhere = try #require(try await store.plan(id: planned.id))
        elsewhere.date = day(6)
        try await store.upsert([elsewhere])

        await settle(viewModel) { undo.undo() }

        #expect(try await store.plan(id: planned.id) == elsewhere)
        #expect(viewModel.errorMessage?.contains("changed since") == true)
    }

    @Test("Workouts are planned for today or later, by the toolbar on today or the start of a month ahead")
    func planningDays() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [])

        #expect(!viewModel.canPlan(on: day(-1), asOf: today))
        #expect(viewModel.canPlan(on: today, asOf: today))
        #expect(viewModel.canPlan(on: day(1), asOf: today))
        #expect(viewModel.defaultPlanningDay(asOf: today) == viewModel.calendar.startOfDay(for: today))
        viewModel.startPlanning(on: day(-1), asOf: today)
        #expect(viewModel.planningDay == nil)

        await viewModel.showMonth(offset: 1, asOf: today)
        #expect(viewModel.defaultPlanningDay(asOf: today) == viewModel.month)
        await viewModel.showMonth(offset: -2, asOf: today)
        #expect(viewModel.defaultPlanningDay(asOf: today) == viewModel.calendar.startOfDay(for: today))
    }

    @Test("Choosing a day deselects and stores nothing; selecting a workout ends the choice")
    func choosing() async throws {
        let (store, viewModel) = try await makeViewModel(plans: [plan(1)])
        let entry = try #require(entries(viewModel).first)
        viewModel.select(entry)

        viewModel.startPlanning(on: day(2), asOf: today)
        #expect(viewModel.selectedEntryID == nil)
        #expect(viewModel.isPlanningDay(day(2)))

        viewModel.select(entry)
        #expect(viewModel.planningDay == nil)
        #expect(try await store.plans(in: day(-30)...day(60)).count == 1)
    }

    @Test("A chosen workout is planned at once, selected and in the graph; undo removes it and its workout")
    func planAtOnce() async throws {
        let (store, viewModel) = try await makeViewModel(plans: [plan(2)])
        let undo = undoManager(for: viewModel)
        viewModel.startPlanning(on: day(2), asOf: today)

        #expect(await viewModel.plan(templateID: BuiltInWorkoutTemplates.easyRun.id, on: day(2), asOf: today))

        #expect(viewModel.planningDay == nil)
        #expect(entries(viewModel).count == 2)
        let selected = try #require(viewModel.selectedEntry(in: viewModel.weeks(asOf: today)))
        #expect(selected.title != "Steady")
        #expect(try await store.workouts().count == 2)

        await settle(viewModel) { undo.undo() }
        #expect(entries(viewModel).count == 1)
        #expect(try await store.workouts().count == 1)
        await settle(viewModel) { undo.redo() }
        #expect(entries(viewModel).count == 2)
        #expect(try await store.workouts().count == 2)
    }

    @Test("A workout planned on a day the calendar doesn't show takes it to that month")
    func planElsewhere() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [])

        #expect(await viewModel.plan(templateID: BuiltInWorkoutTemplates.easyRun.id, on: day(75), asOf: today))

        #expect(viewModel.calendar.component(.month, from: viewModel.month) == 1)
        #expect(viewModel.selectedEntry(in: viewModel.weeks(asOf: today)) != nil)
    }

    @Test("Nothing is planned in the past, or with a workout the library doesn't offer")
    func planRefused() async throws {
        let (store, viewModel) = try await makeViewModel(plans: [])

        #expect(await viewModel.plan(templateID: BuiltInWorkoutTemplates.easyRun.id, on: day(-1), asOf: today) == false)
        #expect(await viewModel.plan(templateID: UUID(), on: day(1), asOf: today) == false)

        #expect(try await store.plans(in: day(-30)...day(60)).isEmpty)
        #expect(viewModel.errorMessage?.contains("passed") == true)
    }

    @Test("Editors asked for one after another end with the last one's")
    func editorOrder() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [plan(1), plan(2)])
        let all = entries(viewModel)

        let first = Task { await viewModel.openEditor(for: all[0]) }
        let second = Task { await viewModel.openEditor(for: all[1]) }
        await first.value
        await second.value

        #expect(viewModel.planEdit?.planID == all[1].planID)
    }

    @Test("One workout's library entry is the same as in the whole list")
    func libraryEntry() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [plan(2)])
        await viewModel.reloadLibrary()
        let id = BuiltInWorkoutTemplates.easyRun.id

        let one = viewModel.library.entry(templateID: id, asOf: today)

        #expect(one != nil)
        #expect(one == viewModel.library.entries(asOf: today).first { $0.id == id })
        #expect(viewModel.library.entry(templateID: UUID(), asOf: today) == nil)
    }

    @Test("The library lists the workouts by sport, and a search narrows them")
    func library() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [])
        await viewModel.reloadLibrary()

        let all = viewModel.librarySections(matching: "", asOf: today)
        #expect(all.flatMap(\.entries).count == viewModel.library.templates.count)
        let found = viewModel.librarySections(matching: "easy run", asOf: today).flatMap(\.entries)
        #expect(found.contains { $0.id == BuiltInWorkoutTemplates.easyRun.id })
        #expect(found.count < all.flatMap(\.entries).count)
        #expect(viewModel.librarySections(matching: "no such workout", asOf: today).isEmpty)
    }

    @Test("A workout of the library and one in the calendar are never selected together")
    func librarySelection() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [plan(1)])
        let entry = try #require(entries(viewModel).first)
        viewModel.select(entry)

        viewModel.select(templateID: BuiltInWorkoutTemplates.easyRun.id)
        #expect(viewModel.selectedEntryID == nil)
        #expect(viewModel.selectedTemplate(asOf: today)?.id == BuiltInWorkoutTemplates.easyRun.id)

        viewModel.select(entry)
        #expect(viewModel.selectedTemplate(asOf: today) == nil)

        viewModel.select(templateID: BuiltInWorkoutTemplates.easyRun.id)
        viewModel.deselect()
        #expect(viewModel.selectedTemplate(asOf: today) == nil)
    }

    @Test("A workout dropped from the library is planned on that day")
    func libraryDrop() async throws {
        let (store, viewModel) = try await makeViewModel(plans: [])
        let easy = CalendarDrag.template(BuiltInWorkoutTemplates.easyRun.id)
        viewModel.select(templateID: BuiltInWorkoutTemplates.easyRun.id)

        #expect(viewModel.dropAction(easy, to: day(-1), wantsCopy: false, asOf: today) == nil)
        #expect(viewModel.dropAction(.template(UUID()), to: day(2), wantsCopy: false, asOf: today) == nil)
        #expect(viewModel.dropAction(easy, to: day(2), wantsCopy: false, asOf: today) == .copy)

        await viewModel.drop(easy, on: day(2), wantsCopy: false, asOf: today)

        #expect(viewModel.selectedTemplateID == nil)
        #expect(try await store.plans(in: day(-30)...day(60)).count == 1)
        #expect(viewModel.selectedEntry(in: viewModel.weeks(asOf: today))?.status == .planned)
    }

    @Test("What is dragged travels as text, and other text is not taken")
    func dragText() {
        let id = UUID()
        for drag in [CalendarDrag.plan(id), .template(id)] {
            #expect(CalendarDrag(text: drag.text) == drag)
        }
        #expect(CalendarDrag(text: "hello") == nil)
        #expect(CalendarDrag(text: "template:hello") == nil)
    }

    @Test("The grid is whole weeks from the athlete's first weekday, around the month")
    func grid() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [])
        let weeks = viewModel.weeks(asOf: today)

        #expect(weeks.count == 5)
        #expect(weeks.allSatisfy { $0.days.count == 7 })
        #expect(viewModel.calendar.component(.weekday, from: weeks[0].days[0].date) == 2)
        #expect(weeks.flatMap(\.days).filter(\.isInMonth).count == 30)
        #expect(weeks.flatMap(\.days).filter(\.isToday).count == 1)
        #expect(viewModel.weekdaySymbols.count == 7)
    }

    @Test("A plan is planned, missed, or done and not yet uploaded")
    func statuses() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [plan(-3), plan(-1, completedBy: UUID()), plan(0), plan(2)])

        #expect(entries(viewModel).map(\.status) == [.missed, .doneNotUploaded, .planned, .planned])
        #expect(entries(viewModel).map(\.isMovable) == [true, false, true, true])
    }

    @Test("A plan whose workout is here shows once, as that workout")
    func completed() async throws {
        let activity = Activity(source: .manual, sport: .running, start: day(-1), duration: 1800, distanceMeters: 5000)
        let (_, viewModel) = try await makeViewModel(plans: [plan(-1, completedBy: activity.id)], activities: [activity])

        let entry = try #require(entries(viewModel).first)
        #expect(entries(viewModel).count == 1)
        #expect(entry.status == .completed)
        #expect(entry.id == activity.id)
        #expect(entry.title == "Steady")
        #expect(entry.duration == 1800)
        #expect(!entry.isMovable)
    }

    @Test("The athlete's own name for a workout wins over its plan's (IOS-119)")
    func ownTitle() async throws {
        let activity = Activity(source: .manual, sport: .running, start: day(-1), duration: 1800, title: "Club night")
        let (_, viewModel) = try await makeViewModel(plans: [plan(-1, completedBy: activity.id)], activities: [activity])

        #expect(entries(viewModel).first?.title == "Club night")
    }

    @Test("A week with a plan not yet uploaded is incomplete, and counts it in neither total")
    func totals() async throws {
        // Monday was done and not uploaded, today and Wednesday are planned; the Saturday before is missed.
        let (_, viewModel) = try await makeViewModel(plans: [plan(-3), plan(-1, completedBy: UUID()), plan(0), plan(1)])
        let week = try #require(viewModel.weeks(asOf: today).first { $0.days.contains(where: \.isToday) })

        #expect(week.isIncomplete)
        #expect(week.notUploadedCount == 1)
        #expect(week.planned.count == 2)
        #expect(week.planned.duration == 7200)
        #expect(week.completed.count == 0)
        #expect(viewModel.weeks(asOf: today).filter(\.isIncomplete).count == 1)
    }

    @Test("Moving a plan keeps its time of day and stores it")
    func move() async throws {
        let planned = plan(0)
        let (store, viewModel) = try await makeViewModel(plans: [planned])
        let target = viewModel.calendar.startOfDay(for: day(3))

        #expect(await viewModel.move(planID: planned.id, to: target, asOf: today))

        let stored = try #require(try await store.plan(id: planned.id))
        #expect(viewModel.calendar.isDate(stored.date, inSameDayAs: target))
        #expect(viewModel.calendar.component(.hour, from: stored.date) == 22)
        #expect(viewModel.plan(id: planned.id)?.date == stored.date)
    }

    @Test("A missed plan can be moved to today; nothing moves into the past or onto its own day")
    func moveRules() async throws {
        let missed = plan(-3)
        let (_, viewModel) = try await makeViewModel(plans: [missed])

        #expect(viewModel.dropAction(planID: missed.id, to: today, wantsCopy: false, asOf: today) == .move)
        #expect(viewModel.dropAction(planID: missed.id, to: day(-1), wantsCopy: false, asOf: today) == nil)
        #expect(viewModel.dropAction(planID: missed.id, to: day(-3), wantsCopy: true, asOf: today) == nil)
        #expect(viewModel.dropAction(planID: UUID(), to: day(1), wantsCopy: false, asOf: today) == nil)
    }

    @Test("A plan the iPhone linked since the last load isn't moved")
    func moveAfterRemoteLink() async throws {
        var planned = plan(0)
        let (store, viewModel) = try await makeViewModel(plans: [planned])
        planned.completedActivityID = UUID()
        try await store.upsert([planned])

        #expect(await viewModel.move(planID: planned.id, to: day(2), asOf: today) == false)

        #expect(try await store.plan(id: planned.id)?.date == planned.date)
        #expect(entries(viewModel).map(\.status) == [.doneNotUploaded])
    }

    @Test("Copying adds a plan with the same workout and leaves the first one")
    func copy() async throws {
        var planned = plan(0)
        planned.expectedLoadOverride = 80
        planned.cycleID = UUID()
        let (store, viewModel) = try await makeViewModel(plans: [planned])

        #expect(viewModel.dropAction(planID: planned.id, to: day(3), wantsCopy: true, asOf: today) == .copy)
        #expect(await viewModel.drop(planID: planned.id, on: day(3), wantsCopy: true, asOf: today))

        #expect(entries(viewModel).count == 2)
        #expect(try await store.plan(id: planned.id)?.date == planned.date)
        let copy = try #require(viewModel.model.plans.first { $0.id != planned.id })
        #expect(copy.workoutID == planned.workoutID)
        #expect(copy.expectedLoadOverride == 80)
        #expect(copy.cycleID == nil)
        #expect(copy.completedActivityID == nil)
        #expect(copy.planID == viewModel.model.activeTrainingPlan?.id)
        #expect(viewModel.calendar.isDate(copy.date, inSameDayAs: day(3)))
    }

    @Test("Without the copy key a drop moves, and adds nothing")
    func dropMoves() async throws {
        let planned = plan(0)
        let (_, viewModel) = try await makeViewModel(plans: [planned])

        #expect(await viewModel.drop(planID: planned.id, on: day(2), wantsCopy: false, asOf: today))

        #expect(viewModel.model.plans.map(\.id) == [planned.id])
    }

    @Test("A done plan is copied, with or without the copy key")
    func dropDone() async throws {
        let done = plan(-1, completedBy: UUID())
        let (store, viewModel) = try await makeViewModel(plans: [done])

        #expect(viewModel.dropAction(planID: done.id, to: day(2), wantsCopy: false, asOf: today) == .copy)
        #expect(await viewModel.drop(planID: done.id, on: day(2), wantsCopy: false, asOf: today))

        #expect(try await store.plan(id: done.id)?.date == done.date)
        #expect(entries(viewModel).map(\.status) == [.doneNotUploaded, .planned])
    }

    @Test("Showing another month loads it")
    func months() async throws {
        let (_, viewModel) = try await makeViewModel(plans: [plan(45)])
        #expect(entries(viewModel).isEmpty)

        // 45 days on is 29 December.
        await viewModel.showMonth(offset: 1, asOf: today)
        #expect(viewModel.calendar.component(.month, from: viewModel.month) == 12)
        #expect(entries(viewModel).count == 1)

        await viewModel.showToday(asOf: today)
        #expect(viewModel.calendar.component(.month, from: viewModel.month) == 11)
    }

    @Test("Figures are written with a mark for forecasts")
    func figures() {
        #expect(MonthCalendarFormat.figures(duration: 2700, distanceMeters: 8000, distanceSystem: .metric) == "45 min · 8 km")
        #expect(MonthCalendarFormat.figures(duration: 0, distanceMeters: nil) == "–")
    }

    @Test("Only a finished, successful import brings changes")
    func cloudImport() {
        #expect(CloudImport.bringsChanges(type: .import, endDate: today, succeeded: true))
        #expect(!CloudImport.bringsChanges(type: .import, endDate: nil, succeeded: true))
        #expect(!CloudImport.bringsChanges(type: .import, endDate: today, succeeded: false))
        #expect(!CloudImport.bringsChanges(type: .export, endDate: today, succeeded: true))
    }

    @Test("A download shows while any import is running")
    func downloadStatus() {
        let status = CloudDownloadStatus(center: NotificationCenter())
        let first = UUID()
        let second = UUID()
        #expect(!status.isDownloading)

        status.record(CloudImport.Progress(id: first, hasEnded: false, succeeded: false))
        status.record(CloudImport.Progress(id: second, hasEnded: false, succeeded: false))
        status.record(CloudImport.Progress(id: second, hasEnded: true, succeeded: true))
        #expect(status.isDownloading)

        status.record(CloudImport.Progress(id: first, hasEnded: true, succeeded: true))
        #expect(!status.isDownloading)
    }

    @Test("an import that ended while the calendar was loading is still to be read")
    func unreadImport() async throws {
        let status = CloudDownloadStatus(center: NotificationCenter())
        let (_, viewModel) = try await makeViewModel(plans: [])
        viewModel.finishedImports = { status.finishedImports }
        await viewModel.load(asOf: today)
        #expect(!viewModel.hasUnreadImports)
        let id = UUID()
        status.record(CloudImport.Progress(id: id, hasEnded: false, succeeded: false))
        status.record(CloudImport.Progress(id: id, hasEnded: true, succeeded: false))
        #expect(!viewModel.hasUnreadImports, "a failed import brought nothing")
        status.record(CloudImport.Progress(id: id, hasEnded: true, succeeded: true))
        #expect(viewModel.hasUnreadImports)
        await viewModel.load(asOf: today)
        #expect(!viewModel.hasUnreadImports)
    }

    @Test("The session's calendar sees an import that ended since it was read")
    func sessionCountsImports() async {
        let session = PlanningSession {
            let store = InMemoryStore()
            return TrainingModel(
                stores: StoreSet(
                    activityStore: store, planStore: store, workoutStore: store,
                    cycleStore: store, raceStore: store, athleteStore: store
                ),
                athlete: .fixture()
            )
        }
        await session.open(asOf: today)
        guard case .ready(let viewModel) = session.state else { Issue.record("Not ready"); return }
        #expect(!viewModel.hasUnreadImports)

        session.download.record(CloudImport.Progress(id: UUID(), hasEnded: true, succeeded: true))

        #expect(viewModel.hasUnreadImports)
    }

    @Test("an import stays unread when the calendar couldn't be read")
    func failedLoadKeepsImportUnread() async {
        let store = InMemoryStore()
        let activities = FailingActivityStore(base: store)
        await activities.setFailsRangeReads(true)
        let viewModel = MonthCalendarViewModel(
            model: TrainingModel(
                stores: StoreSet(
                    activityStore: activities, planStore: store, workoutStore: store,
                    cycleStore: store, raceStore: store, athleteStore: store
                ),
                athlete: .fixture()
            ),
            today: today
        )
        viewModel.finishedImports = { 1 }

        await viewModel.load(asOf: today)

        #expect(viewModel.errorMessage != nil)
        #expect(viewModel.hasUnreadImports)
    }

    @Test("A session opens once, and tries again after a failure")
    func session() async throws {
        struct Broken: Error {}
        var attempts = 0
        let session = PlanningSession {
            attempts += 1
            if attempts == 1 { throw Broken() }
            let store = InMemoryStore()
            return TrainingModel(
                stores: StoreSet(
                    activityStore: store, planStore: store, workoutStore: store,
                    cycleStore: store, raceStore: store, athleteStore: store
                ),
                athlete: .fixture()
            )
        }

        await session.open(asOf: today)
        guard case .failed = session.state else { Issue.record("Not failed"); return }
        await session.open(asOf: today)
        await session.open(asOf: today)
        guard case .ready = session.state else { Issue.record("Not ready"); return }
        #expect(attempts == 2)
    }
}
