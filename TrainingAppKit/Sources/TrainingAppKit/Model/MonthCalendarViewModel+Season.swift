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
        /// "Base · Week 11 · Recovery" (a build week has no third part), where the micro-cycle starts or the
        /// grid does; `nil` where it goes on.
        public let label: String?
        /// The label in full, for the pointer and VoiceOver.
        public let description: String
        public let phase: CyclePhase
        /// Its band is in the secondary colour rather than the phase's.
        public let isRecovery: Bool
        public var id: UUID { cycleID }
    }

    /// One planned or completed workout, as counted into the cycles' figures.
    struct CycleWork: Equatable, Sendable {
        let date: Date
        let isDone: Bool
        let duration: TimeInterval?
        let distanceMeters: Double?
        var isEstimated = false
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

    /// Reads the training plans, and the cycles of the one the Plans side shows.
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
            seasonWork = []
            seasonCyclesPlanID = nil
            return
        }
        let cycles = try await model.cycles(ofPlan: id, in: Date.distantPast...Date.distantFuture)
            .sorted { ($0.dateRange.lowerBound, $0.name) < ($1.dateRange.lowerBound, $1.name) }
        var work: [CycleWork] = []
        if let first = cycles.map(\.dateRange.lowerBound).min(), let last = cycles.map(\.dateRange.upperBound).max() {
            work = try await self.work(ofPlan: id, in: days(first...last))
        }
        guard id == shownPlanID else { return }
        seasonCycles = cycles
        seasonWork = work
        seasonCyclesPlanID = id
    }

    /// The training plan the Plans side shows the cycles of.
    var shownPlan: PlansViewModel.Entry? {
        shownPlanID.flatMap { seasonPlans.entry(id: $0) }
    }

    /// The plans listed: all, or with `currentOnly` the one in use and the drafts still to come.
    func listedPlans(currentOnly: Bool, asOf today: Date = .now) -> [PlansViewModel.Entry] {
        guard currentOnly else { return seasonPlans.entries }
        let start = calendar.startOfDay(for: today)
        return seasonPlans.entries.filter { entry in
            switch entry.plan.status {
            case .active: true
            case .draft: entry.dateSpan.map { $0.upperBound >= start } ?? true
            case .archived, .cancelled: false
            }
        }
    }

    /// Shows the phases of a listed plan, when the shown one isn't listed.
    ///
    /// - Parameter keepingSelection: Leaves a selected plan or cycle, and so its plan, as it is: for a
    ///   change of the list, such as archiving the plan being looked at, rather than of the filter.
    func showListedPlan(currentOnly: Bool, keepingSelection: Bool = false, asOf today: Date = .now) async {
        if keepingSelection, selectedPlanID != nil || selectedCycleID != nil { return }
        let listed = listedPlans(currentOnly: currentOnly, asOf: today)
        guard !listed.contains(where: { $0.id == shownPlanID }) else { return }
        if selectedPlanID != nil || selectedCycleID != nil { deselect() }
        shownPlanID = (listed.first(where: \.isActive) ?? listed.first)?.id
        await readSeasonCycles()
    }

    /// One meso- or micro-cycle in the outline with those inside it.
    struct CycleNode: Identifiable, Equatable {
        let cycle: TrainingCycle
        let name: String
        let children: [CycleNode]
        var id: UUID { cycle.id }
    }

    /// Meso-cycles of one phase that follow each other: the first division of a plan. Not stored.
    struct PhaseNode: Identifiable, Equatable {
        /// The id of its first cycle.
        let id: UUID
        let phase: CyclePhase
        let dateRange: ClosedRange<Date>
        let cycles: [CycleNode]
    }

    /// The shown plan's cycles by phase, then meso-cycle, then micro-cycle. A macro-cycle is the plan's
    /// own span and isn't listed, unless there is nothing inside it.
    func phaseOutline() -> [PhaseNode] {
        // Not another plan's under this one's name.
        guard seasonCyclesPlanID == shownPlanID else { return [] }
        let byID = Dictionary(seasonCycles.map { ($0.id, $0) }, uniquingKeysWith: { one, _ in one })
        let children = Dictionary(grouping: seasonCycles) { $0.parentID.flatMap { byID[$0]?.id } }
        var seen: Set<UUID> = []
        func node(_ cycle: TrainingCycle) -> CycleNode {
            let inside = (children[cycle.id] ?? []).filter { seen.insert($0.id).inserted }
            return CycleNode(
                cycle: cycle, name: CycleSchedule.displayName(of: cycle, in: seasonCycles, calendar: calendar),
                children: inside.map(node)
            )
        }
        var top: [TrainingCycle] = []
        for cycle in children[nil] ?? [] {
            if cycle.level == .macro, let inside = children[cycle.id] {
                top += inside
            } else {
                top.append(cycle)
            }
        }
        top.sort { ($0.dateRange.lowerBound, $0.name) < ($1.dateRange.lowerBound, $1.name) }
        seen = Set(top.map(\.id))
        var groups: [[TrainingCycle]] = []
        for cycle in top {
            if let last = groups.last?.last, last.phase == cycle.phase, last.parentID == cycle.parentID {
                groups[groups.count - 1].append(cycle)
            } else {
                groups.append([cycle])
            }
        }
        return groups.map { group in
            let end = group.map(\.dateRange.upperBound).max() ?? group[0].dateRange.upperBound
            return PhaseNode(
                id: group[0].id, phase: group[0].phase, dateRange: group[0].dateRange.lowerBound...end,
                cycles: group.map(node)
            )
        }
    }

    /// What the shown plan has planned, and when it is in use what was done, in the days of `range`.
    func figures(in range: ClosedRange<Date>) -> CycleFigures {
        Self.figures(of: seasonWork, in: days(range), isInUse: shownPlan?.isActive == true)
    }

    private static func figures(of work: [CycleWork], in range: ClosedRange<Date>, isInUse: Bool) -> CycleFigures {
        var figures = CycleFigures()
        var done = Totals()
        for item in work where range.contains(item.date) {
            if item.isDone {
                done.add(duration: item.duration, distanceMeters: item.distanceMeters, isEstimated: item.isEstimated)
            } else {
                figures.planned.add(
                    duration: item.duration, distanceMeters: item.distanceMeters, isEstimated: item.isEstimated
                )
            }
        }
        if isInUse { figures.done = done }
        return figures
    }

    /// From the start of the first day of `range` to the end of its last.
    private func days(_ range: ClosedRange<Date>) -> ClosedRange<Date> {
        let start = calendar.startOfDay(for: range.lowerBound)
        let last = calendar.startOfDay(for: range.upperBound)
        let after = calendar.date(byAdding: .day, value: 1, to: last) ?? last
        return start...after.addingTimeInterval(-1)
    }

    /// The plan's planned workouts in `range`, done or not, and when it is the one in use the completed ones.
    private func work(ofPlan planID: UUID?, in range: ClosedRange<Date>) async throws -> [CycleWork] {
        let statistics = StatisticsCalculator(estimator: libraryEstimate.estimator)
        let workouts = Dictionary(
            try await model.stores.workoutStore.workouts().map { ($0.id, $0) }, uniquingKeysWith: { one, _ in one }
        )
        var work = try await model.stores.planStore.plans(in: range)
            .filter { $0.planID == planID }
            .map { plan in
                let summary = MicroCycleViewModel.PlannedCardSummary.make(
                    plan: plan, workout: workouts[plan.workoutID], athlete: model.athlete, calculator: statistics
                )
                return CycleWork(
                    date: plan.date, isDone: false, duration: summary.duration, distanceMeters: summary.distanceMeters,
                    isEstimated: summary.isDurationEstimated || summary.isDistanceEstimated
                )
            }
        if planID == nil || planID == model.activeTrainingPlan?.id {
            work += try await model.stores.activityStore.activityListItems(in: range).map {
                CycleWork(
                    date: $0.start, isDone: true, duration: $0.duration, distanceMeters: $0.distanceMeters
                )
            }
        }
        return work
    }

    /// "3 Nov 2026 – 9 Nov 2026".
    func dates(of cycle: TrainingCycle) -> String {
        dates(cycle.dateRange)
    }

    /// "30 Nov – 6 Dec", under a cycle's name in the sidebar.
    func shortDates(_ range: ClosedRange<Date>) -> String {
        let format = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        return "\(range.lowerBound.formatted(format)) – \(range.upperBound.formatted(format))"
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

    /// The micro-cycles of the plan in use, in the order of their days.
    func microCycles() -> [TrainingCycle] {
        model.cycles.filter { $0.level == .micro }
            .sorted { ($0.dateRange.lowerBound, $0.id.uuidString) < ($1.dateRange.lowerBound, $1.id.uuidString) }
    }

    /// The parts of `micros`, from ``microCycles()``, that lie in the week starting at `days`'s first day.
    func cycleSegments(of micros: [TrainingCycle], days: [Date], isFirstWeek: Bool) -> [CycleSegment] {
        let calendar = self.calendar
        guard let first = days.first, let last = days.last else { return [] }
        var segments: [CycleSegment] = []
        var taken = -1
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
            var parts = [micro.phase.title, CycleSchedule.displayName(of: micro, in: model.cycles, calendar: calendar)]
            if let load = micro.loadLabel { parts.append(load) }
            let text = parts.joined(separator: " · ")
            let isLabelled = start >= first || (isFirstWeek && column == 0)
            segments.append(CycleSegment(
                cycleID: micro.id, column: column, days: to - column + 1, label: isLabelled ? text : nil,
                description: "\(text), \(dates(of: micro))", phase: micro.phase, isRecovery: micro.isRecoveryMicro
            ))
        }
        return segments
    }

    // MARK: - Selecting

    /// Selects a training plan: the Plans side shows its cycles, the inspector the plan.
    func select(trainingPlanID id: UUID) async {
        deselect()
        selectedPlanID = id
        shownPlanID = id
        requestInspector()
        await readSeasonCycles()
    }

    /// Selects a cycle, and has the Plans side show its plan.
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

    /// Shows the first month of a phase's days.
    func showMonth(of range: ClosedRange<Date>, asOf today: Date = .now) async {
        guard !calendar.isDate(range.lowerBound, equalTo: month, toGranularity: .month) else { return }
        await showMonth(containing: range.lowerBound, asOf: today)
    }

    /// Selects the cycle and shows its first month, as a click in the outline does.
    func show(cycleID id: UUID, asOf today: Date = .now) async {
        await select(cycleID: id)
        guard let start = seasonCycles.first(where: { $0.id == id })?.dateRange.lowerBound,
              !calendar.isDate(start, equalTo: month, toGranularity: .month)
        else { return }
        await showMonth(containing: start, asOf: today)
    }

    func readSeasonCycles() async {
        do {
            try await reloadSeasonCycles()
        } catch {
            errorMessage = "The cycles couldn't be read: \(error.localizedDescription)"
        }
    }

    /// Whether today lies in these days of the plan in use.
    func isCurrent(_ range: ClosedRange<Date>, asOf today: Date = .now) -> Bool {
        shownPlan?.isActive == true && days(range).contains(today)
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

    /// Asks to archive the plan; the view confirms (APP-81).
    func askToArchive(trainingPlanID id: UUID) {
        guard let entry = seasonPlans.entry(id: id), entry.plan.status != .archived else { return }
        planToArchive = entry
    }

    func archive(trainingPlanID id: UUID) async {
        await changeTrainingPlan(id) { await $0.archive($1) }
    }

    /// Stores an empty draft plan, to be named in the inspector, and selects it. Like a copy, it isn't
    /// undone: it can be deleted.
    func newTrainingPlan() async {
        guard !isCreating else { return }
        isCreating = true
        defer { isCreating = false }
        let plan: TrainingPlan? = await enqueue { [self] in
            errorMessage = nil
            let plan = await seasonPlans.create(named: "New Plan")
            if let error = seasonPlans.actionError {
                errorMessage = error
                seasonPlans.actionError = nil
            }
            return plan
        }.value
        guard let plan else { return }
        // The cursor goes to its name, not the calendar.
        keepsSidebarFocus = true
        await select(trainingPlanID: plan.id)
        newItemID = plan.id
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
        var names = [CycleSchedule.displayName(of: cycle, in: cycles, calendar: calendar)]
        var parent = cycle.parentID.flatMap { byID[$0] }
        var seen: Set<UUID> = [cycle.id]
        while let current = parent, seen.insert(current.id).inserted {
            names.insert(CycleSchedule.shortName(of: current, in: cycles), at: 0)
            parent = current.parentID.flatMap { byID[$0] }
        }
        return names.joined(separator: " › ")
    }

    private func figures(of cycle: TrainingCycle) async throws -> CycleFigures {
        let range = days(cycle.dateRange)
        let work = try await work(ofPlan: cycle.planID, in: range)
        let isInUse = cycle.planID == nil || cycle.planID == model.activeTrainingPlan?.id
        return Self.figures(of: work, in: range, isInUse: isInUse)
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
                target.notes = TrainingCycle.normalizedNotes(typed.notes)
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
                    own.notes = target.notes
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
                let warning = try await write(change.after, asOf: today)
                edit.base = changed[stored.id] ?? stored
                // What couldn't be saved stays as typed.
                if problems.isEmpty, edit.draft == typed { edit.draft = CycleDraft(edit.base, calendar: calendar) }
                register(change)
                await load(asOf: today)
                errorMessage = warning ?? errorMessage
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
    ///
    /// - Returns: What to tell the athlete when the cycles were stored but the workouts couldn't follow:
    ///   the change then stands, and can be undone.
    private func write(_ cycles: [TrainingCycle], asOf today: Date) async throws -> String? {
        try await model.add(cycles, asOf: today)
        do {
            try await movePlans(to: cycles)
            return nil
        } catch {
            return "The cycle was saved, but its planned workouts couldn't be moved along: \(error.localizedDescription)"
        }
    }

    private func movePlans(to cycles: [TrainingCycle]) async throws {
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
            let warning = try await write(change.after, asOf: today)
            await load(asOf: today)
            await show(cycleID: change.cycleID, asOf: today)
            errorMessage = warning ?? errorMessage
        } catch {
            errorMessage = "\(change.name) couldn't be undone or redone: \(error.localizedDescription)"
        }
    }
}
