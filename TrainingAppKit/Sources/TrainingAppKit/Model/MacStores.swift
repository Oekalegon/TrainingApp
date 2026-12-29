import Foundation
import MapLibrary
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

    /// The pieces of the joined workout `id`, as the iPhone sent them (APP-78); empty for an ordinary one.
    var joinedParts: @Sendable (UUID) async -> [JoinedPart] {
        { [inbox] id in await inbox.annotations().joins[id] ?? [] }
    }

    func link(onChange: @escaping @MainActor (LinkReceiver.Summary) async -> Void) async throws -> MacLinkViewModel {
        let store = try await store()
        return MacLinkViewModel(
            secrets: KeychainLinkSecrets(account: "mac"),
            receiver: LinkReceiver(
                inbox: inbox, store: store, routes: store, mapBlocksFolder: Self.mapBlocksFolder, courses: store,
                heights: Self.heightFiles),
            onChange: { summary in
                // The workouts went in behind the model's back: its saved fitness figures are stale.
                if summary.changedSomething { try? await store.markDirty(from: .distantPast) }
                await onChange(summary)
            },
            defaults: .standard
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

    /// The height grids the Mac made, for the iPhone to fetch (IOS-163); only the Mac makes any.
    private static var heightFiles: HeightFiles? {
        #if os(macOS)
        .app
        #else
        nil
        #endif
    }

    /// When each course is first used from the day of `today` on (IOS-160): the soonest planned workout or race that
    /// has it, or planned workout whose template has it as default (TRN-56), so that its map is built in time.
    static func courseUses(
        in store: some PlanStore & RaceStore & WorkoutLibraryStore & CourseStore, asOf today: Date, calendar: Calendar = .current
    ) async throws -> [UUID: Date] {
        let coming = calendar.startOfDay(for: today)...Date.distantFuture
        var uses: [UUID: Date] = [:]
        let defaults = try await store.templateCourseDefaults()
        var templateIDs: [UUID: UUID] = [:]
        if !defaults.isEmpty {
            for workout in try await store.workouts() { templateIDs[workout.id] = workout.templateID }
        }
        for plan in try await store.plans(in: coming) {
            let id = plan.courseID ?? templateIDs[plan.workoutID].flatMap { defaults[$0] }
            if let id, id != PlannedActivity.noCourseID { uses[id] = min(uses[id] ?? .distantFuture, plan.date) }
        }
        for race in try await store.races(in: coming) {
            if let id = race.courseID { uses[id] = min(uses[id] ?? .distantFuture, race.date) }
        }
        return uses
    }

    #if os(macOS)
    /// The map blocks for the routes the iPhone sent (MVP4-106). Only the Mac builds maps.
    func maps() async throws -> MacMapsModel {
        let conditions = SystemMapBuildConditions(folder: URL.applicationSupportDirectory)
        let store = try await store()
        let model = MacMapsModel(
            routes: store, builder: GeofabrikMacBuilder.app(), conditions: conditions, courses: store,
            courseUses: { try await Self.courseUses(in: store, asOf: $0) })
        // A pause for the network ends when the connection changes (MVP4-107); the first report ends the wait for it
        // at launch.
        conditions.start { [weak model] in
            Task { @MainActor in await model?.conditionsChanged() }
        }
        return model
    }

    /// The heights of the built blocks (IOS-163), paused as the maps are.
    ///
    /// - Parameter conditions: The maps' own (``MacMapsModel/conditions``), which watch the network. Conditions of their
    ///   own would never hear from the network and keep the heights waiting for good (IOS-165).
    static func heights(conditions: (any MapBuildConditions)?) -> MacHeightsModel {
        MacHeightsModel(files: .app, source: CopernicusElevationSource.app(), conditions: conditions)
    }

    /// The route maps of the workout inspector (MVP4-107, part b): the blocks the Mac built, shown through a map
    /// library of the Mac's own, which is shown the new blocks after each batch. A workout that is opened has its
    /// missing blocks built first.
    func routeSource(
        maps: MacMapsModel, route: @escaping @MainActor (UUID) async throws -> ActivityRoute?
    ) -> ActivityRouteSource {
        let blocksFolder = GeofabrikMacBuilder.app().blocksFolder
        let library = MapLibrary(root: blocksFolder.deletingLastPathComponent().appending(path: "Library"))
        let blocks = MacMapBlocks(folder: blocksFolder)
        blocks.show(in: library)
        maps.onBuilt = { blocks.show(in: library) }
        return ActivityRouteSource(
            library: library, supply: { .builtHere }, route: route,
            note: { [weak maps] route in await maps?.want(route) },
            noteTiles: { [weak maps] tiles in await maps?.want(tiles: tiles) })
    }
    #endif
}
