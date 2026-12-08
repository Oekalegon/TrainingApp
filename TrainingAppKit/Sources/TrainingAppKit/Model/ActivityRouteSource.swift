import Foundation
import MapLibrary
import TrainingCore

/// What the activity sheet needs to put a route on a map (MVP4-109). Set once on the app's tabs and read by every
/// activity sheet, wherever it is opened from.
/// A class, so that the environment sees the same one from render to render.
@MainActor
final class ActivityRouteSource {
    let library: MapLibrary
    /// Whether a map that isn't here will be asked of a Mac: the iPhone is paired with one (MVP4-107).
    let asksMac: @MainActor () -> Bool
    private let load: @MainActor (UUID) async throws -> ActivityRoute?
    private let note: @Sendable (ActivityRoute) async -> Void
    /// The last route's noting, for tests to wait on.
    private(set) var noting: Task<Void, Never>?

    /// - Parameters:
    ///   - route: Reads a workout's route.
    ///   - note: Remembers the map blocks a route lacks (``WantedMapBlocks``).
    init(
        library: MapLibrary, asksMac: @escaping @MainActor () -> Bool,
        route: @escaping @MainActor (UUID) async throws -> ActivityRoute?,
        note: @escaping @Sendable (ActivityRoute) async -> Void
    ) {
        self.library = library
        self.asksMac = asksMac
        self.load = route
        self.note = note
    }

    /// ``route(activityID:)`` as a value, for ``ActivityRouteLine`` to read with.
    var reader: @MainActor (UUID) async throws -> ActivityRoute? {
        { try await self.route(activityID: $0) }
    }

    /// A workout's route. The blocks it lacks are noted on the side, so that the map isn't kept waiting.
    func route(activityID: UUID) async throws -> ActivityRoute? {
        let route = try await load(activityID)
        if let route {
            let note = note
            noting = Task { await note(route) }
        }
        return route
    }
}
