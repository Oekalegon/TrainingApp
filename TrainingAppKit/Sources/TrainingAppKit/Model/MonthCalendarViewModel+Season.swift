import Foundation
import Observation
import TrainingCore

/// The season on the Mac (MAC-106): the training plans and their cycles listed beside the calendar, each
/// micro-cycle of the active plan as a band over its days, and both changed in the inspector.
///
/// A cycle's changes and a plan's new name are saved as they are made, and undone and redone like the
/// changes to the plans. Activating, archiving, duplicating and deleting a training plan are not.
extension MonthCalendarViewModel {
    /// The part of a micro-cycle that lies in one week of the grid.
    public struct CycleSegment: Identifiable, Equatable, Sendable {
        /// The micro-cycle.
        public let cycleID: UUID
        /// The first day of the week it covers, from 0.
        public let column: Int
        /// How many days of the week it covers.
        public let days: Int
        /// "Base · Week 11 · Recovery", where the micro-cycle starts or the grid does; `nil` where it goes on.
        public let label: String?
        /// The label in full, for the pointer and VoiceOver.
        public let description: String
        public let phase: CyclePhase
        public var id: UUID { cycleID }
    }

    /// What a cycle holds, in its training plan.
    struct CycleFigures: Equatable, Sendable {
        /// Every planned workout in its days, done or not.
        var planned = Totals()
        /// The completed workouts in its days; `nil` for a plan that isn't the one in use.
        var done: Totals?
    }

    /// The editor of one cycle, and the cycle as stored when the editor last agreed with it.
    @Observable
    @MainActor
    final class CycleEdit {
        var base: TrainingCycle
        var draft: CycleDraft
        /// Why something chosen or typed isn't saved.
        var problems: [String] = []
        /// The lengths a micro-cycle can have; `nil` when its length can't be changed.
        var lengthRange: ClosedRange<Int>?
        /// The names of the cycles around it and its own: "Spring Marathon › Meso 2 › Week 11".
        var breadcrumb: String
        /// The phases to choose from.
        var phases: [CyclePhase]
        var figures: CycleFigures
        var id: UUID { base.id }

        init(
            base: TrainingCycle, draft: CycleDraft, lengthRange: ClosedRange<Int>?, breadcrumb: String,
            phases: [CyclePhase], figures: CycleFigures
        ) {
            self.base = base
            self.draft = draft
            self.lengthRange = lengthRange
            self.breadcrumb = breadcrumb
            self.phases = phases
            self.figures = figures
        }
    }

    /// One change to cycles of one plan.
    struct CycleChange: Sendable {
        let name: String
        /// The cycle that was changed in the inspector.
        let cycleID: UUID
        let before: [TrainingCycle]
        /// The same cycles, in the same order.
        let after: [TrainingCycle]

        var reversed: CycleChange {
            CycleChange(name: name, cycleID: cycleID, before: after, after: before)
        }
    }

    // MARK: - Reading

    /// Reads the training plans, and the cycles of the one the Season side shows.
    func reloadSeason() async {
        await seasonPlans.reload()
        if let error = seasonPlans.loadError { errorMessage = error }
        let entries = seasonPlans.entries
        if shownPlanID == nil || !entries.contains(where: { $0.id == shownPlanID }) {
            shownPlanID = (seasonPlans.activeEntry ?? entries.first)?.id
        }
        await readSeasonCycles()
        if let id = selectedPlanID, !entries.contains(where: { $0.id == id }) { deselect() }
    }

    private func reloadSeasonCycles() async throws {
        guard let id = shownPlanID else {
            seasonCycles = []
            return
        }
        let cycles = try await model.cycles(ofPlan: id, in: Date.distantPast...Date.distantFuture)
        guard id == shownPlanID else { return }
        seasonCycles = cycles.sorted { ($0.dateRange.lowerBound, $0.name) < ($1.dateRange.lowerBound, $1.name) }
    }

    /// The training plan the Season side shows the cycles of.
    var shownPlan: PlansViewModel.Entry? {
        shownPlanID.flatMap { seasonPlans.entry(id: $0) }
    }

    /// One cycle of the shown plan with those inside it.
    struct CycleNode: Identifiable, Equatable {
        let cycle: TrainingCycle
        let name: String
        /// How far inside other cycles it is.
        let depth: Int
        let hasChildren: Bool
        var id: UUID { cycle.id }
    }

    /// The shown plan's cycles as an outline, those inside a cycle of `collapsed` left out.
    func cycleOutline(collapsed: Set<UUID> = []) -> [CycleNode] {
        let ids = Set(seasonCycles.map(\.id))
        let children = Dictionary(grouping: seasonCycles) { $0.parentID.flatMap { ids.contains($0) ? $0 : nil } }
        var nodes: [CycleNode] = []
        var seen: Set<UUID> = []
        func add(_ parent: UUID?, depth: Int) {
            for cycle in children[parent] ?? [] where seen.insert(cycle.id).inserted {
                let hasChildren = children[cycle.id] != nil
                nodes.append(CycleNode(
                    cycle: cycle, name: CycleSchedule.shortName(of: cycle, in: seasonCycles), depth: depth,
                    hasChildren: hasChildren
                ))
                if !collapsed.contains(cycle.id) { add(cycle.id, depth: depth + 1) }
            }
        }
        add(nil, depth: 0)
        return nodes
    }

    /// "3 Nov 2026 – 9 Nov 2026".
    func dates(of cycle: TrainingCycle) -> String {
        dates(cycle.dateRange)
    }

    /// "3 Nov – 9 Nov", for the narrow Season side.
    func shortDates(of cycle: TrainingCycle) -> String {
        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        return "\(cycle.dateRange.lowerBound.formatted(format)) – \(cycle.dateRange.upperBound.formatted(format))"
    }

    func dates(_ range: ClosedRange<Date>) -> String {
        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated).year()
        return "\(range.lowerBound.formatted(format)) – \(range.upperBound.formatted(format))"
    }

    /// The race the plan builds towards, by its own field or its macro-cycle's.
    func targetRace(of plan: TrainingPlan) -> Race? {
        let id = plan.targetRaceID
            ?? (shownPlanID == plan.id ? seasonCycles.lazy.compactMap(\.targetRaceID).first : nil)
        return id.flatMap { id in allRaces.first { $0.id == id } }
    }

    /// The micro-cycles of the plan in use that lie in the week starting at `days`'s first day.
    func cycleSegments(days: [Date], isFirstWeek: Bool) -> [CycleSegment] {
        let calendar = self.calendar
        guard let first = days.first, let last = days.last else { return [] }
        var segments: [CycleSegment] = []
        var taken = -1
        let micros = model.cycles.filter { $0.level == .micro }
            .sorted { ($0.dateRange.lowerBound, $0.id.uuidString) < ($1.dateRange.lowerBound, $1.id.uuidString) }
        for micro in micros {
            let start = calendar.startOfDay(for: micro.dateRange.lowerBound)
            let end = calendar.startOfDay(for: micro.dateRange.upperBound)
            guard start <= last, end >= first,
                  let from = days.firstIndex(where: { $0 >= start }),
                  let to = days.lastIndex(where: { $0 <= end }),
                  // Cycles don't overlap; should two arrive from two devices, the first has the days.
                  to > taken
            else { continue }
            let column = max(from, taken + 1)
            guard column <= to else { continue }
            taken = to
            var parts = [micro.phase.title, CycleSchedule.shortName(of: micro, in: model.cycles)]
            // A legacy recovery micro has the recovery phase and role both; say it once.
            if let role = micro.loadRole, role.rawValue != micro.phase.id { parts.append(role.rawValue.capitalized) }
            let text = parts.joined(separator: " · ")
            let isLabelled = start >= first || (isFirstWeek && column == 0)
            segments.append(CycleSegment(
                cycleID: micro.id, column: column, days: to - column + 1, label: isLabelled ? text : nil,
                description: "\(text), \(dates(of: micro))", phase: micro.phase
            ))
        }
        return segments
    }

    // MARK: - Selecting

    /// Selects a training plan: the Season side shows its cycles, the inspector the plan.
    func select(trainingPlanID id: UUID) async {
        deselect()
        selectedPlanID = id
        shownPlanID = id
        requestInspector()
        await readSeasonCycles()
    }

    /// Selects a cycle, and has the Season side show its plan.
    func select(cycleID id: UUID) async {
        deselect()
        selectedCycleID = id
        requestInspector()
        let cycle = seasonCycles.first { $0.id == id } ?? model.cycles.first { $0.id == id }
        if let planID = cycle?.planID, planID != shownPlanID {
            shownPlanID = planID
            await readSeasonCycles()
        }
    }

    /// Selects the cycle and shows its first month, as a click in the outline does.
    func show(cycleID id: UUID, asOf today: Date = .now) async {
        await select(cycleID: id)
        guard let start = seasonCycles.first(where: { $0.id == id })?.dateRange.lowerBound,
              !calendar.isDate(start, equalTo: month, toGranularity: .month)
        else { return }
        await showMonth(containing: start, asOf: today)
    }

    private func readSeasonCycles() async {
        do {
            try await reloadSeasonCycles()
        } catch {
            errorMessage = "The cycles couldn't be read: \(error.localizedDescription)"
        }
    }

    /// Whether today lies in the cycle.
    func isCurrent(_ cycle: TrainingCycle, asOf today: Date = .now) -> Bool {
        let day = calendar.startOfDay(for: today)
        return calendar.startOfDay(for: cycle.dateRange.lowerBound) <= day
            && day <= calendar.startOfDay(for: cycle.dateRange.upperBound)
    }

    // MARK: - Training plans

    /// Selects the plan, with the cursor in its name.
    func askToRename(trainingPlanID id: UUID) async {
        await select(trainingPlanID: id)
        newItemID = id
    }

    func activate(trainingPlanID id: UUID) async {
        await changeTrainingPlan(id) { await $0.activate($1) }
    }

    func archive(trainingPlanID id: UUID) async {
        await changeTrainingPlan(id) { await $0.archive($1) }
    }

    /// Makes a draft copy of the plan, and selects it.
    func duplicate(trainingPlanID id: UUID) async {
        var copy: TrainingPlan?
        await changeTrainingPlan(id) { plans, entry in copy = await plans.duplicate(entry) }
        if let copy { await select(trainingPlanID: copy.id) }
    }

    /// Asks to delete the plan; the view confirms, since this isn't undone. A plan with a completed
    /// workout, and the one in use, can't be deleted.
    func askToDelete(trainingPlanID id: UUID) {
        guard let entry = seasonPlans.entry(id: id), canDelete(entry) else { return }
        planToDelete = entry
    }

    func canDelete(_ entry: PlansViewModel.Entry) -> Bool {
        entry.canDelete && !entry.isActive
    }

    /// Deletes the plan with its cycles and workouts. The undo history is cleared with it: it can hold
    /// changes to what is gone now, which would come back without their plan.
    func delete(trainingPlanID id: UUID) async {
        await changeTrainingPlan(id) { await $0.delete($1) }
        guard seasonPlans.entry(id: id) == nil else { return }
        undoManager?.removeAllActions(withTarget: self)
        if selectedPlanID == id { deselect() }
    }

    private func changeTrainingPlan(
        _ id: UUID, _ change: @escaping @MainActor (PlansViewModel, PlansViewModel.Entry) async -> Void
    ) async {
        await enqueue { [self] in
            guard let entry = seasonPlans.entry(id: id) else { return }
            errorMessage = nil
            await change(seasonPlans, entry)
            if let error = seasonPlans.actionError {
                errorMessage = error
                seasonPlans.actionError = nil
            }
        }.value
    }

    /// Gives the plan a new name. An empty one is refused.
    ///
    /// - Returns: `false` when there was a new name and it couldn't be saved.
    @discardableResult
    func rename(trainingPlanID id: UUID, from old: String, to name: String, asOf today: Date = .now) async -> Bool {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard new != old else { return true }
        guard !new.isEmpty else {
            errorMessage = "A plan needs a name."
            return false
        }
        return await enqueue { [self] in
            do {
                guard try await storedPlanName(id) == old else {
                    await load(asOf: today)
                    errorMessage = "The plan changed elsewhere, so its new name wasn't saved."
                    return false
                }
                try await applyName(new, toPlan: id)
                registerRename(id: id, from: old, to: new)
                return true
            } catch {
                errorMessage = "The plan couldn't be renamed: \(error.localizedDescription)"
                return false
            }
        }.value
    }

    private func storedPlanName(_ id: UUID) async throws -> String? {
        try await model.stores.trainingPlanStore?.trainingPlan(id: id)?.name
    }

    private func applyName(_ name: String, toPlan id: UUID) async throws {
        try await model.renameTrainingPlan(id: id, to: name)
        errorMessage = nil
        await reloadSeason()
        revision += 1
    }

    private func registerRename(id: UUID, from old: String, to new: String) {
        register(name: "Rename Plan") { target in
            // Now, while the manager is still undoing, so that this lands on its redo stack (or the other way).
            target.registerRename(id: id, from: new, to: old)
            target.enqueue {
                do {
                    guard try await target.storedPlanName(id) == new else {
                        await target.load(asOf: target.now())
                        target.errorMessage = "Rename Plan couldn't be undone or redone: the plan has changed since."
                        return
                    }
                    try await target.applyName(old, toPlan: id)
                    await target.select(trainingPlanID: id)
                } catch {
                    target.errorMessage = "Rename Plan couldn't be undone or redone: \(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - Editing cycles

    /// The editor of the cycle with `id`, once ``openCycleEditor(id:)`` has made it.
    func cycleEdit(id: UUID) -> CycleEdit? {
        cycleEdit.flatMap { $0.id == id ? $0 : nil }
    }

    /// Makes the editor of the cycle, or replaces it when the cycle was changed elsewhere.
    func openCycleEditor(id: UUID) async {
        await enqueue { [self] in
            do {
                guard let stored = try await model.stores.cycleStore.cycle(id: id) else {
                    if cycleEdit?.id == id { cycleEdit = nil }
                    if selectedCycleID == id { deselect() }
                    return
                }
                let siblings = try await cycles(besides: stored)
                let range = CycleSchedule.lengthRange(of: stored, in: siblings, calendar: calendar)
                let breadcrumb = breadcrumb(of: stored, in: siblings)
                let figures = try await figures(of: stored)
                if let edit = cycleEdit(id: id), edit.base == stored {
                    edit.lengthRange = range
                    edit.breadcrumb = breadcrumb
                    edit.figures = figures
                } else {
                    cycleEdit = CycleEdit(
                        base: stored, draft: CycleDraft(stored, calendar: calendar), lengthRange: range,
                        breadcrumb: breadcrumb, phases: CycleSchedule.phases(in: siblings), figures: figures
                    )
                }
            } catch {
                errorMessage = "The cycle couldn't be read: \(error.localizedDescription)"
            }
        }.value
    }

    /// Every cycle of the plan `cycle` belongs to, itself included.
    private func cycles(besides cycle: TrainingCycle) async throws -> [TrainingCycle] {
        try await model.stores.cycleStore.cycles(in: Date.distantPast...Date.distantFuture)
            .filter { $0.planID == cycle.planID }
    }

    private func breadcrumb(of cycle: TrainingCycle, in cycles: [TrainingCycle]) -> String {
        let byID = Dictionary(cycles.map { ($0.id, $0) }, uniquingKeysWith: { one, _ in one })
        var names = [CycleSchedule.shortName(of: cycle, in: cycles)]
        var parent = cycle.parentID.flatMap { byID[$0] }
        var seen: Set<UUID> = [cycle.id]
        while let current = parent, seen.insert(current.id).inserted {
            names.insert(CycleSchedule.shortName(of: current, in: cycles), at: 0)
            parent = current.parentID.flatMap { byID[$0] }
        }
        return names.joined(separator: " › ")
    }

    private func figures(of cycle: TrainingCycle) async throws -> CycleFigures {
        let calendar = self.calendar
        let start = calendar.startOfDay(for: cycle.dateRange.lowerBound)
        let last = calendar.startOfDay(for: cycle.dateRange.upperBound)
        let after = calendar.date(byAdding: .day, value: 1, to: last) ?? last
        let range = start...after.addingTimeInterval(-1)
        let statistics = StatisticsCalculator(estimator: libraryEstimate.estimator)
        let workouts = Dictionary(
            try await model.stores.workoutStore.workouts().map { ($0.id, $0) }, uniquingKeysWith: { one, _ in one }
        )
        var figures = CycleFigures()
        for plan in try await model.stores.planStore.plans(in: range) where plan.planID == cycle.planID {
            let summary = MicroCycleViewModel.PlannedCardSummary.make(
                plan: plan, workout: workouts[plan.workoutID], athlete: model.athlete, calculator: statistics
            )
            figures.planned.add(
                duration: summary.duration, distanceMeters: summary.distanceMeters,
                isEstimated: summary.isDurationEstimated || summary.isDistanceEstimated
            )
        }
        let isInUse = cycle.planID == nil || cycle.planID == model.activeTrainingPlan?.id
        if isInUse {
            var done = Totals()
            for activity in try await model.stores.activityStore.activityListItems(in: range) {
                done.add(duration: activity.duration, distanceMeters: activity.distanceMeters, isEstimated: false)
            }
            figures.done = done
        }
        return figures
    }

    /// Saves what was changed in the cycle's editor, unless the cycle changed elsewhere in the meantime. A
    /// new length moves the boundary with the next micro-cycle; planned workouts keep their days. A
    /// meso-cycle's new phase goes to the micro-cycles in it that had its old one.
    ///
    /// - Returns: `false` when there was a change and it couldn't be saved.
    @discardableResult
    func save(_ edit: CycleEdit, asOf today: Date = .now) async -> Bool {
        await enqueue { [self] in
            do {
                let calendar = self.calendar
                let original = CycleDraft(edit.base, calendar: calendar)
                // What is saved here; more may be chosen while it is being stored.
                let typed = edit.draft
                guard typed != original else {
                    edit.problems = []
                    return true
                }
                guard let stored = try await model.stores.cycleStore.cycle(id: edit.id), stored == edit.base else {
                    let isGone = try await model.stores.cycleStore.cycle(id: edit.id) == nil
                    await discard(edit, asOf: today)
                    if !isGone { errorMessage = "The cycle changed elsewhere, so your change wasn't saved." }
                    return false
                }
                let all = try await cycles(besides: stored)
                var problems: [String] = []
                var target = stored
                let name = typed.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if name.isEmpty {
                    problems.append("A cycle needs a name.")
                } else if typed.name != original.name {
                    target.name = name
                }
                target.phase = typed.phase
                if target.level == .micro { target.loadRole = typed.loadRole ?? target.loadRole }

                var changed: [UUID: TrainingCycle] = [:]
                if typed.lengthInDays != original.lengthInDays {
                    let resized = CycleSchedule.resized(target, to: typed.lengthInDays, in: all, calendar: calendar)
                    if resized.isEmpty {
                        problems.append("The next micro-cycle can't give or take that many days.")
                    }
                    for cycle in resized { changed[cycle.id] = cycle }
                }
                for cycle in CycleSchedule.following(stored, to: target.phase, in: all) { changed[cycle.id] = cycle }
                if var own = changed[target.id] {
                    own.name = target.name
                    own.phase = target.phase
                    own.loadRole = target.loadRole
                    changed[target.id] = own
                } else if target != stored {
                    changed[target.id] = target
                }
                edit.problems = problems
                guard !changed.isEmpty else { return problems.isEmpty }

                let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { one, _ in one })
                // The changed cycle first.
                let after = changed.values.sorted {
                    ($0.id == stored.id ? 0 : 1, $0.id.uuidString) < ($1.id == stored.id ? 0 : 1, $1.id.uuidString)
                }
                let change = CycleChange(
                    name: "Change Cycle", cycleID: stored.id, before: after.compactMap { byID[$0.id] }, after: after
                )
                try await write(change.after, asOf: today)
                edit.base = changed[stored.id] ?? stored
                // What couldn't be saved stays as typed.
                if problems.isEmpty, edit.draft == typed { edit.draft = CycleDraft(edit.base, calendar: calendar) }
                errorMessage = nil
                register(change)
                await load(asOf: today)
                return true
            } catch {
                await discard(edit, asOf: today)
                errorMessage = "The cycle couldn't be saved: \(error.localizedDescription)"
                return false
            }
        }.value
    }

    /// Drops an editor whose change can't be saved, so that the inspector shows what is stored.
    private func discard(_ edit: CycleEdit, asOf today: Date) async {
        if cycleEdit === edit { cycleEdit = nil }
        await load(asOf: today)
    }

    /// Stores the cycles in one write, and has the planned workouts that name one of the micro-cycles among
    /// them name the one their day is in now.
    private func write(_ cycles: [TrainingCycle], asOf today: Date) async throws {
        try await model.add(cycles, asOf: today)
        let micros = cycles.filter { $0.level == .micro }
        guard micros.count > 1 else { return }
        let calendar = self.calendar
        let ids = Set(micros.map(\.id))
        let moved = try await model.stores.planStore.plans(in: Date.distantPast...Date.distantFuture)
            .filter { plan in plan.cycleID.map(ids.contains) ?? false }
            .compactMap { plan -> PlannedActivity? in
                let day = calendar.startOfDay(for: plan.date)
                guard let micro = micros.first(where: {
                    calendar.startOfDay(for: $0.dateRange.lowerBound) <= day
                        && day <= calendar.startOfDay(for: $0.dateRange.upperBound)
                }), micro.id != plan.cycleID else { return nil }
                var plan = plan
                plan.cycleID = micro.id
                return plan
            }
        if !moved.isEmpty { try await model.stores.planStore.upsert(moved) }
    }

    private func register(_ change: CycleChange) {
        register(name: change.name) { target in
            // Now, while the manager is still undoing, so that this lands on its redo stack (or the other way).
            target.register(change.reversed)
            target.enqueue { await target.apply(change.reversed, asOf: target.now()) }
        }
    }

    /// Takes the cycles from ``CycleChange/before`` to ``CycleChange/after``, unless they are no longer as
    /// before: a change made since, here or on another device, is never overwritten.
    private func apply(_ change: CycleChange, asOf today: Date) async {
        do {
            for cycle in change.before {
                guard try await model.stores.cycleStore.cycle(id: cycle.id) == cycle else {
                    await load(asOf: today)
                    errorMessage = "\(change.name) couldn't be undone or redone: the cycle has changed since."
                    return
                }
            }
            try await write(change.after, asOf: today)
            errorMessage = nil
            await load(asOf: today)
            await show(cycleID: change.cycleID, asOf: today)
        } catch {
            errorMessage = "\(change.name) couldn't be undone or redone: \(error.localizedDescription)"
        }
    }
}
