import Foundation
import TrainingCore
import TrainingPersistence

/// The Mac app's stores, opened once: the model and the link with the iPhone are built on them.
@MainActor
final class MacStores {
    private var opening: Task<SwiftDataStore, Error>?
    private let inbox = LinkInbox.app()

    private func store() async throws -> SwiftDataStore {
        if let opening { return try await opening.value }
        let task = Task { try await TrainingAppEnvironment.openStore() }
        opening = task
        do {
            return try await task.value
        } catch {
            opening = nil
            throw error
        }
    }

    /// A model on the stores, with the athlete profile the iPhone sent, if one came.
    func model() async throws -> TrainingModel {
        try await TrainingAppEnvironment.model(on: try await store(), athlete: await inbox.profile())
    }

    func link(onChange: @escaping @MainActor (LinkReceiver.Summary) async -> Void) async throws -> MacLinkViewModel {
        let store = try await store()
        return MacLinkViewModel(
            secrets: KeychainLinkSecrets(account: "mac"),
            receiver: LinkReceiver(inbox: inbox, store: store, routes: store, mapBlocksFolder: Self.mapBlocksFolder),
            onChange: { summary in
                // The workouts went in behind the model's back: its saved fitness figures are stale.
                if summary.changedSomething { try? await store.markDirty(from: .distantPast) }
                await onChange(summary)
            }
        )
    }

    /// The blocks the Mac has built, for the iPhone to fetch (MVP4-106); only the Mac builds any.
    private static var mapBlocksFolder: URL? {
        #if os(macOS)
        GeofabrikMacBuilder.app().blocksFolder
        #else
        nil
        #endif
    }

    #if os(macOS)
    /// The map blocks for the routes the iPhone sent (MVP4-106). Only the Mac builds maps.
    func maps() async throws -> MacMapsModel {
        MacMapsModel(routes: try await store(), builder: GeofabrikMacBuilder.app())
    }
    #endif
}
