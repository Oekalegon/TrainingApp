import Foundation
import Observation
import TrainingCore

/// Races and goals on the Mac (MAC-105): listed beside the calendar, made at once with starting values,
/// changed in the inspector with each change saved as it is made, and deleted; all of it undone and redone
/// like the changes to the plans.
extension MonthCalendarViewModel {
    /// The editor of one race or goal, and the record as stored when the editor last agreed with it.
    @Observable
    @MainActor
    final class RecordEdit<Draft: RecordDraft> {
        var base: Draft.Record
        var draft: Draft
        /// Why something typed isn't saved.
        var problems: [String] = []
        var id: UUID { base.id }

        init(base: Draft.Record, draft: Draft) {
            self.base = base
            self.draft = draft
        }
    }

    typealias RaceEdit = RecordEdit<RaceDraft>
    typealias GoalEdit = RecordEdit<GoalDraft>

    /// One change to one race or goal.
    struct RecordChange<Record: CalendarRecord>: Sendable {
        /// What the Edit menu calls it: "Move Race".
        let name: String
        let id: UUID
        /// `nil` when the change added it.
        let before: Record?
        /// `nil` when the change removed it.
        let after: Record?

        var reversed: RecordChange {
            RecordChange(name: name, id: id, before: after, after: before)
        }
    }

    // MARK: - Reading

    /// Reads every race and goal, whenever they are: the model holds only the races of the shown weeks.
    func reloadRacesAndGoals() async throws {
        let races = try await model.stores.raceStore.races(in: Date.distantPast...Date.distantFuture)
        let goals = try await model.stores.goalStore?.goals() ?? []
        allRaces = races.sorted { ($0.date, $0.priority.rank, $0.name) < ($1.date, $1.priority.rank, $1.name) }
        allGoals = goals.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
    }

    /// The races today or later, the nearest first.
    func upcomingRaces(asOf today: Date = .now) -> [Race] {
        let start = calendar.startOfDay(for: today)
        return allRaces.filter { $0.date >= start }
    }

    /// The races whose day has passed, the latest first.
    func pastRaces(asOf today: Date = .now) -> [Race] {
        let start = calendar.startOfDay(for: today)
        return allRaces.filter { $0.date < start }.reversed()
    }

    /// "15 Mar 2027 · in 14 weeks"; a past race has its date alone.
    func timing(of race: Race, asOf today: Date = .now) -> String {
        let date = date(of: race)
        return timeLeft(to: race, asOf: today).map { "\(date) · \($0)" } ?? date
    }

    private func date(of race: Race) -> String {
        race.date.formatted(
            Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated).year()
        )
    }

    /// "in 14 weeks"; `nil` for a past race.
    private func timeLeft(to race: Race, asOf today: Date) -> String? {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: race.date)
        ).day ?? 0
        return switch days {
        case ..<0: nil
        case 0: "today"
        case 1: "tomorrow"
        case 2..<14: "in \(days) days"
        default: "in \(days / 7) weeks"
        }
    }

    /// "in 14 weeks"; a past race has its date.
    func countdown(to race: Race, asOf today: Date = .now) -> String {
        timeLeft(to: race, asOf: today) ?? date(of: race)
    }

    // MARK: - Selecting

    func select(raceID: UUID) {
        deselect()
        selectedRaceID = raceID
        requestInspector()
    }

    func select(goalID: UUID) {
        deselect()
        selectedGoalID = goalID
        requestInspector()
    }

    /// Selects the race and shows its month, as a click in the list does.
    func show(raceID: UUID, asOf today: Date = .now) async {
        select(raceID: raceID)
        if let race = allRaces.first(where: { $0.id == raceID }), !isInShownMonth(race.date) {
            await showMonth(containing: race.date, asOf: today)
        }
    }

    private func isInShownMonth(_ date: Date) -> Bool {
        calendar.isDate(date, equalTo: month, toGranularity: .month)
    }

    var selectedRace: Race? {
        selectedRaceID.flatMap { id in allRaces.first { $0.id == id } }
    }

    var selectedGoal: Goal? {
        selectedGoalID.flatMap { id in allGoals.first { $0.id == id } }
    }

    // MARK: - Making

    /// Stores a new race on `day`, a 10K of secondary priority to be changed in the inspector, and selects it,
    /// going to its month when the calendar doesn't show its day. One new item at a time, so that a double
    /// click makes one.
    ///
    /// - Returns: Whether it was added.
    @discardableResult
    func newRace(on day: Date, asOf today: Date = .now) async -> Bool {
        guard canPlan(on: day, asOf: today) else {
            errorMessage = "That day has passed: pick today or a later day."
            return false
        }
        guard !isCreating else { return false }
        isCreating = true
        defer { isCreating = false }
        let race = Race(name: "New Race", date: calendar.startOfDay(for: day), priority: .secondary, distanceMeters: 10_000)
        guard await add(race, asOf: today) else { return false }
        if !gridRange().contains(race.date) { await showMonth(containing: race.date, asOf: today) }
        select(raceID: race.id)
        newItemID = race.id
        requestInspector()
        return true
    }

    /// Stores a new goal in the athlete's own words, to be changed in the inspector, and selects it.
    ///
    /// - Returns: Whether it was added.
    @discardableResult
    func newGoal(asOf today: Date = .now) async -> Bool {
        guard !isCreating else { return false }
        isCreating = true
        defer { isCreating = false }
        let goal = Goal(name: "New Goal", target: .freeText)
        guard await add(goal, asOf: today) else { return false }
        select(goalID: goal.id)
        newItemID = goal.id
        requestInspector()
        return true
    }

    private func add<Record: CalendarRecord>(_ record: Record, asOf today: Date) async -> Bool {
        await changeRecord("added", asOf: today) { [self] in
            try await record.store(in: model, asOf: today)
            return RecordChange(name: "New \(Record.noun)", id: record.id, before: nil, after: record)
        }
    }

    // MARK: - Editing

    /// The editor of the race with `id`, once ``openRaceEditor(id:)`` has made it.
    func raceEdit(id: UUID) -> RaceEdit? {
        raceEdit.flatMap { $0.id == id ? $0 : nil }
    }

    func goalEdit(id: UUID) -> GoalEdit? {
        goalEdit.flatMap { $0.id == id ? $0 : nil }
    }

    /// Makes the editor of the race, or replaces it when the race was changed elsewhere.
    func openRaceEditor(id: UUID) async {
        await enqueue { [self] in
            guard let stored = await read(Race.self, id: id) else {
                if raceEdit?.id == id { raceEdit = nil }
                return
            }
            guard raceEdit?.base != stored else { return }
            raceEdit = RaceEdit(base: stored, draft: RaceDraft(stored, calendar: calendar))
        }.value
    }

    func openGoalEditor(id: UUID) async {
        await enqueue { [self] in
            guard let stored = await read(Goal.self, id: id) else {
                if goalEdit?.id == id { goalEdit = nil }
                return
            }
            guard goalEdit?.base != stored else { return }
            goalEdit = GoalEdit(base: stored, draft: GoalDraft(stored))
        }.value
    }

    /// The stored record for an editor; `nil` when it is gone, or can't be read, which the status bar says.
    private func read<Record: CalendarRecord>(_ type: Record.Type, id: UUID) async -> Record? {
        do {
            return try await Record.stored(id: id, in: model)
        } catch {
            errorMessage = "The \(Record.noun.lowercased()) couldn't be read: \(error.localizedDescription)"
            return nil
        }
    }

    /// Saves what was changed in the race's editor. A selected race moved out of the shown weeks takes the
    /// calendar to its month.
    ///
    /// - Returns: `false` when there was a change and it couldn't be saved.
    @discardableResult
    func save(_ edit: RaceEdit, asOf today: Date = .now) async -> Bool {
        let before = edit.base.date
        let saved = await saveRecord(edit, asOf: today) { [self] in if raceEdit === edit { raceEdit = nil } }
        if saved, selectedRaceID == edit.id, edit.base.date != before, !gridRange().contains(edit.base.date) {
            await showMonth(containing: edit.base.date, asOf: today)
        }
        return saved
    }

    @discardableResult
    func save(_ edit: GoalEdit, asOf today: Date = .now) async -> Bool {
        await saveRecord(edit, asOf: today) { [self] in if goalEdit === edit { goalEdit = nil } }
    }

    /// Saves what can be read from `edit`, unless the record changed elsewhere in the meantime.
    private func saveRecord<Draft: RecordDraft>(
        _ edit: RecordEdit<Draft>, asOf today: Date, drop: @escaping @MainActor () -> Void
    ) async -> Bool {
        await enqueue { [self] in
            let (record, problems) = edit.draft.applied(to: edit.base, asOf: today)
            edit.problems = problems
            guard record != edit.base else { return true }
            var isOutdated = false
            let saved = await performRecord("saved", asOf: today) { () async throws -> RecordChange<Draft.Record>? in
                let stored = try await Draft.Record.stored(id: edit.id, in: model)
                guard stored == edit.base else {
                    // A deleted one needs no word about the change still pending for it.
                    isOutdated = stored != nil
                    return nil
                }
                try await record.store(in: model, asOf: today)
                let change = RecordChange(name: "Change \(Draft.Record.noun)", id: edit.id, before: edit.base, after: record)
                edit.base = record
                return change
            }
            if !saved {
                if isOutdated {
                    errorMessage = "The \(Draft.Record.noun.lowercased()) changed elsewhere, so your change wasn't saved."
                }
                // The inspector then shows what is stored.
                drop()
                revision += 1
            }
            return saved
        }.value
    }

    // MARK: - Moving and deleting

    /// A race can be moved to another day, today or later.
    func canMove(raceID: UUID, to day: Date, asOf today: Date = .now) -> Bool {
        guard let race = allRaces.first(where: { $0.id == raceID }) else { return false }
        return !calendar.isDate(race.date, inSameDayAs: day) && canPlan(on: day, asOf: today)
    }

    @discardableResult
    func move(raceID: UUID, to day: Date, asOf today: Date = .now) async -> Bool {
        guard canMove(raceID: raceID, to: day, asOf: today) else { return false }
        return await changeRecord("moved", asOf: today) { [self] () async throws -> RecordChange<Race>? in
            guard let before = try await Race.stored(id: raceID, in: model) else { return nil }
            var race = before
            race.date = calendar.startOfDay(for: day)
            try await race.store(in: model, asOf: today)
            return RecordChange(name: "Move Race", id: raceID, before: before, after: race)
        }
    }

    /// Deletes the race. A training plan built towards it keeps its cycles and workouts.
    @discardableResult
    func delete(raceID: UUID, asOf today: Date = .now) async -> Bool {
        await delete(Race.self, id: raceID, asOf: today)
    }

    @discardableResult
    func delete(goalID: UUID, asOf today: Date = .now) async -> Bool {
        await delete(Goal.self, id: goalID, asOf: today)
    }

    private func delete<Record: CalendarRecord>(_ type: Record.Type, id: UUID, asOf today: Date) async -> Bool {
        await changeRecord("deleted", asOf: today) { [self] () async throws -> RecordChange<Record>? in
            guard let before = try await Record.stored(id: id, in: model) else { return nil }
            try await Record.delete(id: id, in: model, asOf: today)
            forget(id: id)
            return RecordChange(name: "Delete \(Record.noun)", id: id, before: before, after: nil)
        }
    }

    /// Lets go of a deleted race or goal.
    private func forget(id: UUID) {
        if raceEdit?.id == id { raceEdit = nil }
        if goalEdit?.id == id { goalEdit = nil }
        if selectedRaceID == id || selectedGoalID == id { deselect() }
    }

    // MARK: - Changes and undo

    private func changeRecord<Record: CalendarRecord>(
        _ done: String, asOf today: Date, _ body: @escaping @MainActor () async throws -> RecordChange<Record>?
    ) async -> Bool {
        await enqueue { [self] in await performRecord(done, asOf: today, body) }.value
    }

    /// Makes a change that has its turn already. `body` returns `nil` when what is stored no longer allows it.
    private func performRecord<Record: CalendarRecord>(
        _ done: String, asOf today: Date, _ body: @MainActor () async throws -> RecordChange<Record>?
    ) async -> Bool {
        do {
            guard let change = try await body() else {
                await load(asOf: today)
                return false
            }
            errorMessage = nil
            register(change)
            await rereadAfterChange()
            await refreshGraph(asOf: today)
            return true
        } catch {
            errorMessage = "The \(Record.noun.lowercased()) couldn't be \(done): \(error.localizedDescription)"
            return false
        }
    }

    /// Reads the lists again after a change that has been stored: failing to is not the change failing.
    private func rereadAfterChange() async {
        do {
            try await reloadRacesAndGoals()
        } catch {
            errorMessage = "The races and goals couldn't be read: \(error.localizedDescription)"
        }
    }

    private func register<Record: CalendarRecord>(_ change: RecordChange<Record>) {
        register(name: change.name) { target in
            // Now, while the manager is still undoing, so that this lands on its redo stack (or the other way).
            target.register(change.reversed)
            target.enqueue { await target.apply(change.reversed, asOf: target.now()) }
        }
    }

    /// Takes the record from ``RecordChange/before`` to ``RecordChange/after``, unless it is no longer as
    /// before: a change made since, here or on another device, is never overwritten.
    private func apply<Record: CalendarRecord>(_ change: RecordChange<Record>, asOf today: Date) async {
        do {
            guard try await Record.stored(id: change.id, in: model) == change.before else {
                await load(asOf: today)
                errorMessage = "\(change.name) couldn't be undone or redone: the \(Record.noun.lowercased()) has changed since."
                return
            }
            if let target = change.after {
                try await target.store(in: model, asOf: today)
            } else {
                try await Record.delete(id: change.id, in: model, asOf: today)
                forget(id: change.id)
            }
            errorMessage = nil
            await rereadAfterChange()
            if let race = change.after as? Race {
                select(raceID: race.id)
                if !gridRange().contains(race.date) {
                    await showMonth(containing: race.date, asOf: today)
                    return
                }
            } else if change.after != nil {
                select(goalID: change.id)
            }
            await refreshGraph(asOf: today)
        } catch {
            errorMessage = "\(change.name) couldn't be undone or redone: \(error.localizedDescription)"
        }
    }
}

