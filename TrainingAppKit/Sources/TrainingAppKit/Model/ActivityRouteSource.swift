import Foundation
import GeoCore
import MapLibrary
import TrainingCore

/// What a workout's screen needs to put its route on a map: the iPhone's activity screen (MVP4-109) and the Mac's
/// workout inspector (MVP4-107, part b). Set once, on the iPhone's tabs and the Mac's planning window, and read by
/// every such screen, wherever it is opened from.
/// A class, so that the environment sees the same one from render to render.
@MainActor
final class ActivityRouteSource {
    let library: MapLibrary
    /// Where a map that isn't here comes from: asked of the Mac when the iPhone is paired with one, built by the Mac
    /// itself on the Mac (MVP4-107).
    let supply: @MainActor () -> RouteMapViewModel.Supply
    private let load: @MainActor (UUID) async throws -> ActivityRoute?
    private let note: @Sendable (ActivityRoute) async -> Void
    /// Called with the blocks of every course whose map is made (IOS-160), as `note` is with every route.
    private let noteTiles: @Sendable (Set<TileID>) async -> Void
    /// A route for an activity that has none, for the simulator (IOS-149); it is not noted, since its place isn't real.
    private let fallback: (@MainActor (UUID) -> ActivityRoute?)?
    /// The last route's noting, for tests to wait on.
    private(set) var noting: Task<Void, Never>?

    /// - Parameters:
    ///   - route: Reads a workout's route.
    ///   - note: Called with every route read: on the iPhone it remembers the map blocks the route lacks
    ///     (``WantedMapBlocks``), on the Mac it puts them first in line to be built.
    init(
        library: MapLibrary, supply: @escaping @MainActor () -> RouteMapViewModel.Supply,
        route: @escaping @MainActor (UUID) async throws -> ActivityRoute?,
        note: @escaping @Sendable (ActivityRoute) async -> Void,
        noteTiles: @escaping @Sendable (Set<TileID>) async -> Void = { _ in },
        fallback: (@MainActor (UUID) -> ActivityRoute?)? = nil
    ) {
        self.noteTiles = noteTiles
        self.fallback = fallback
        self.library = library
        self.supply = supply
        self.load = route
        self.note = note
    }

    /// ``route(activityID:)`` as a value, for ``ActivityRouteLine`` to read with.
    var reader: @MainActor (UUID) async throws -> ActivityRoute? {
        { try await self.route(activityID: $0) }
    }

    /// The map of a workout's route, or of the routes of the parts it was joined from; `nil` without a route.
    /// One place for both screens, so they can't come to differ.
    ///
    /// - Parameter parts: The ids of the activities it was joined from; empty for an ordinary one.
    func map(activityID: UUID, parts: [UUID]) async -> RouteMapViewModel? {
        guard let line = await ActivityRouteLine.load(of: activityID, parts: parts, from: reader) else { return nil }
        return RouteMapViewModel(route: line, library: library, supply: supply())
    }

    /// A workout's route. The blocks it lacks are noted on the side, so that the map isn't kept waiting.
    func route(activityID: UUID) async throws -> ActivityRoute? {
        let route = try await load(activityID)
        if let route {
            let note = note
            noting = Task { await note(route) }
            return route
        }
        return fallback?(activityID)
    }
}

extension ActivityRouteSource {
    /// The map of `course` (IOS-158), from the same maps and in the same way as a workout's route: a map the course
    /// lacks is asked of the Mac by a paired iPhone and built on the Mac.
    ///
    /// The blocks the course needs are noted on the side (IOS-160): on the iPhone they are asked of the Mac at once, on
    /// the Mac they are built first.
    func courseMap(_ course: Course) -> RouteMapViewModel? {
        let noteTiles = noteTiles
        noting = Task {
            let tiles = await Task.detached { MapBlockNeeds.tiles(for: course) }.value
            if !tiles.isEmpty { await noteTiles(tiles) }
        }
        return RouteMapViewModel.courseMap(for: course, library: library, supply: supply())
    }

    /// What makes a course's map from `source`, for ``CourseViewModel``; `nil` without one (no maps on this device).
    static func courseMapMaker(_ source: ActivityRouteSource?) -> (@MainActor (Course) -> RouteMapViewModel?)? {
        guard let source else { return nil }
        return { source.courseMap($0) }
    }
}
