#if os(macOS)
import Foundation
import TrainingCore

/// The races as the server's tools see them (APP-79): read from the store, and saved through the app's model, so that
/// fitness is recomputed and the screens follow. The change reaches the iPhone through iCloud like any other.
struct ModelRaceStore: RaceStore {
    let base: any RaceStore
    let model: TrainingModel
    /// Called after a save, for what the model doesn't update itself.
    let onSave: @MainActor @Sendable () async -> Void

    func races(in range: ClosedRange<Date>) async throws -> [Race] { try await base.races(in: range) }

    func race(id: UUID) async throws -> Race? { try await base.race(id: id) }

    func upsert(_ races: [Race]) async throws {
        for race in races { try await model.add(race) }
        await onSave()
    }

    /// No tool deletes a race.
    func deleteRace(id: UUID) async throws { throw CocoaError(.featureUnsupported) }
}
#endif
