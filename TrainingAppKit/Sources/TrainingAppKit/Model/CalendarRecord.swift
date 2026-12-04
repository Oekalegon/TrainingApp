import Foundation
import TrainingCore

/// A race or a goal, as the Mac calendar edits, deletes and brings them back (MAC-105).
protocol CalendarRecord: Identifiable, Equatable, Sendable where ID == UUID {
    /// What the Edit menu and messages call one: "Race".
    static var noun: String { get }
    var name: String { get }
    /// The stored one with `id`; `nil` when there is none.
    @MainActor static func stored(id: UUID, in model: TrainingModel) async throws -> Self?
    @MainActor static func delete(id: UUID, in model: TrainingModel, asOf today: Date) async throws
    @MainActor func store(in model: TrainingModel, asOf today: Date) async throws
}

extension Race: CalendarRecord {
    static var noun: String { "Race" }

    static func stored(id: UUID, in model: TrainingModel) async throws -> Race? {
        try await model.stores.raceStore.race(id: id)
    }

    static func delete(id: UUID, in model: TrainingModel, asOf today: Date) async throws {
        try await model.deleteRace(id: id, asOf: today)
    }

    func store(in model: TrainingModel, asOf today: Date) async throws {
        try await model.add(self, asOf: today)
    }
}

extension Goal: CalendarRecord {
    static var noun: String { "Goal" }

    static func stored(id: UUID, in model: TrainingModel) async throws -> Goal? {
        guard let store = model.stores.goalStore else { throw GoalStoreError.notConfigured }
        return try await store.goal(id: id)
    }

    static func delete(id: UUID, in model: TrainingModel, asOf today: Date) async throws {
        try await model.deleteGoal(id: id)
    }

    func store(in model: TrainingModel, asOf today: Date) async throws {
        try await model.add(self)
    }
}

/// The fields of a race or goal as they are typed in the inspector.
protocol RecordDraft: Equatable {
    associatedtype Record: CalendarRecord
    /// `record` with what was typed. A field that can't be read leaves the record's value as it was, and
    /// says so in `problems`; a field not touched keeps the exact value, however it was written out.
    func applied(to record: Record, asOf today: Date) -> (record: Record, problems: [String])
}
