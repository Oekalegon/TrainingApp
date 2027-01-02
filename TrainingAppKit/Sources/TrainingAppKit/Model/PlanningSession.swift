import Foundation
import GeoCore
import Observation
import TrainingCore
#if os(macOS)
// The tools are a dependency of the Mac build only.
import TrainingTools
#endif

/// What the Mac planning app runs on (MAC-100, `docs/design/mac-app.md`): the model on the app's
/// stores, opened once and used by the calendar window, and the direct link the
/// iPhone sends completed workouts over (MAC-102).
///
/// No HealthKit and no Watch: a Mac can't read Health. Planning data arrives through iCloud. The
/// session never saves the athlete profile: it runs on a blank placeholder until the iPhone's profile
/// arrives (MAC-103), which the link keeps in a file of its own, because saving it through the store
/// would overwrite the athlete's synced preferences.
@Observable
@MainActor
public final class PlanningSession {
    /// Where opening the stores stands.
    public enum State {
        case opening
        case ready(MonthCalendarViewModel)
        case failed(String)
    }

    /// Makes the link, given what to do when something came in over it.
    typealias MakeLink = @MainActor (
        @escaping @MainActor (LinkReceiver.Summary) async -> Void
    ) async throws -> MacLinkViewModel

    public private(set) var state = State.opening
    /// The direct link with the iPhone; `nil` until the stores are open, and for tests and sample data.
    public private(set) var link: MacLinkViewModel?
    /// Made with the session, so it hears the imports that opening the stores starts.
    let download = CloudDownloadStatus()
    /// The map blocks for the athlete's routes (MVP4-106); `nil` until the stores are open, and for tests and sample
    /// data.
    private(set) var maps: MacMapsModel?
    /// The maps of workout routes, for the inspector (MVP4-107, part b); `nil` along with ``maps``.
    private(set) var routeSource: ActivityRouteSource?
    #if os(macOS)
    /// The heights of the built blocks (IOS-163); `nil` along with ``maps``.
    private var heights: MacHeightsModel?
    /// How far the heights of the blocks are being made, for the status bar (IOS-165); `nil` while none are.
    private(set) var heightsProgress: HeightsProgress?
    #endif
    /// Reads the heights for courses (IOS-163); made again when new grids were made.
    private let heightLookup = HeightLookup.app
    private let makeModel: @MainActor () async throws -> TrainingModel
    private let makeLink: MakeLink?
    #if os(macOS)
    /// The server Claude reads the training data from (KIT-14); `nil` for tests. Listens only when switched on.
    var server: TrainingServer?
    #endif
    private let makeMaps: (@MainActor () async throws -> MacMapsModel)?
    /// Makes the inspector's route maps on the blocks the maps model builds, given how to read a workout's route.
    typealias MakeRouteSource = @MainActor (
        MacMapsModel, @escaping @MainActor (UUID) async throws -> ActivityRoute?
    ) -> ActivityRouteSource
    private let makeRouteSource: MakeRouteSource?
    private var isOpening = false
    /// The pieces of a joined workout, from what the iPhone sent (APP-78); `nil` without the link's files.
    private var joinedParts: (@Sendable (UUID) async -> [JoinedPart])?

    #if os(macOS)
    /// Claude's draft, while there is one and the server is on (KIT-20).
    var draftReview: DraftReview? {
        guard let server, case .running = server.state else { return nil }
        return server.drafts.review
    }

    /// The time zone the athlete's days are written in.
    var athleteTimeZone: TimeZone {
        if case .ready(let viewModel) = state { viewModel.model.athlete.timeZone } else { .current }
    }

    /// Writes the draft the athlete reviewed and reloads the calendar. The iPhone gets it through iCloud, and only then
    /// can it be scheduled on the Watch.
    func approveDraft(revision: Int, asOf today: Date = .now) async throws {
        guard let server, case .running = server.state, case .ready(let viewModel) = state else {
            throw PlanSandboxError.closed
        }
        try await server.drafts.approve(revision: revision, on: viewModel.model, today: today)
        await viewModel.load(asOf: today)
        await viewModel.reloadLibrary()
    }

    func discardDraft() async {
        await server?.drafts.discard()
    }
    #endif

    /// A session on the app's own stores, synced through iCloud, with the link to the iPhone.
    public convenience init() {
        let stores = MacStores()
        #if os(macOS)
        let makeMaps: (@MainActor () async throws -> MacMapsModel)? = { try await stores.maps() }
        let makeRouteSource: MakeRouteSource? = { stores.routeSource(maps: $0, route: $1) }
        #else
        let makeMaps: (@MainActor () async throws -> MacMapsModel)? = nil
        let makeRouteSource: MakeRouteSource? = nil
        #endif
        self.init(
            makeModel: { try await stores.model() }, makeLink: { try await stores.link(onChange: $0) }, makeMaps: makeMaps,
            makeRouteSource: makeRouteSource
        )
        joinedParts = stores.joinedParts
        #if os(macOS)
        server = .app()
        #endif
    }

    /// A session on a model of the caller's making (tests, sample data).
    public convenience init(makeModel: @escaping @MainActor () async throws -> TrainingModel) {
        self.init(makeModel: makeModel, makeLink: nil)
    }

    init(
        makeModel: @escaping @MainActor () async throws -> TrainingModel, makeLink: MakeLink?,
        makeMaps: (@MainActor () async throws -> MacMapsModel)? = nil, makeRouteSource: MakeRouteSource? = nil
    ) {
        self.makeModel = makeModel
        self.makeLink = makeLink
        self.makeMaps = makeMaps
        self.makeRouteSource = makeRouteSource
    }

    private func calendarViewModel(on model: TrainingModel, today: Date) -> MonthCalendarViewModel {
        let viewModel = MonthCalendarViewModel(model: model, today: today)
        if let joinedParts { viewModel.joinedParts = joinedParts }
        viewModel.finishedImports = { [download] in download.finishedImports }
        return viewModel
    }

    /// Opens the stores. Does nothing once open, or while another call is opening them; after a failure
    /// it tries again.
    public func open(asOf today: Date = .now) async {
        if case .ready = state { return }
        guard !isOpening else { return }
        isOpening = true
        defer { isOpening = false }
        state = .opening
        do {
            let viewModel = calendarViewModel(on: try await makeModel(), today: today)
            await viewModel.load(asOf: today)
            state = .ready(viewModel)
        } catch {
            state = .failed(error.localizedDescription)
            return
        }
        #if os(macOS)
        // The model of the moment: a new athlete profile replaces it (``received(_:asOf:)``).
        await server?.startIfEnabled(
            model: { [weak self] in
                guard case .ready(let viewModel) = self?.state else { return nil }
                return viewModel.model
            },
            // The calendar keeps its own list of races, and of what it worked out from courses.
            storesChanged: { [weak self] in
                guard case .ready(let viewModel) = self?.state else { return }
                await viewModel.load()
            })
        #endif
        // After the calendar: the Keychain and the network mustn't hold it up.
        if let makeLink, link == nil {
            link = try? await makeLink { [weak self] summary in await self?.received(summary) }
            await link?.start()
        }
        // The blocks routes received earlier need; a build runs for minutes, so it isn't waited for.
        if let makeMaps, maps == nil {
            maps = try? await makeMaps()
            if let maps, let makeRouteSource {
                // The model of the moment: a new athlete profile replaces it (``received(_:asOf:)``).
                routeSource = makeRouteSource(maps) { [weak self] id in
                    guard case .ready(let viewModel) = self?.state else { return nil }
                    return try await viewModel.model.route(activityID: id)
                }
            }
            #if os(macOS)
            if let maps, makeLink != nil {
                heights = MacStores.heights(conditions: maps.conditions)
                maps.afterBuilt = { [weak self] in self?.updateHeights() }
                // The heights at launch wait for the first network report: it starts them again.
                maps.onConditionsChanged = { [weak self] in self?.updateHeights() }
            }
            #endif
            updateMaps()
            updateHeights()
        }
    }

    /// Makes the heights of the built blocks that have none (IOS-163), then fills in the heights of the courses that
    /// lack them, in the background.
    private func updateHeights() {
        #if os(macOS)
        guard let maps, let heights else { return }
        Task {
            let built = await maps.builtTilesForHeights()
            let made = await heights.update(built: built, progress: { [weak self] progress in
                await self?.show(heights: progress)
            })
            if made > 0 {
                await heightLookup.reload()
                // The maps draw the land again with the new grids (IOS-165).
                MapTerrainState.shared.heightsChanged()
            }
            await fillCourseHeights()
        }
        #endif
    }

    #if os(macOS)
    private func show(heights progress: HeightsProgress?) {
        heightsProgress = progress
    }
    #endif

    /// Fills in the heights of the courses that lack them and can have them (IOS-163): after new grids, and after
    /// courses came from the iPhone.
    private func fillCourseHeights() async {
        guard case .ready(let viewModel) = state else { return }
        await CourseHeights.fillAll(in: viewModel.model, lookup: heightLookup)
    }

    /// Builds the map blocks the routes need and that are missing (MVP4-106), in the background.
    private func updateMaps() {
        guard let maps else { return }
        Task { await maps.update() }
    }

    /// Something came in from the iPhone. A new athlete profile needs a new model (only the model itself
    /// may change its athlete, and that would save it); otherwise a reload shows the workouts.
    func received(_ summary: LinkReceiver.Summary, asOf today: Date = .now) async {
        let wanted = summary.wantedBlocks.compactMap { TileID(zoom: MapBlockNeeds.blockZoom, x: $0.x, y: $0.y) }
        maps?.request(Set(wanted))
        // Courses that arrived have their maps built before the workouts' (IOS-160).
        if summary.routes > 0 || summary.courses > 0 || !wanted.isEmpty { updateMaps() }
        if summary.courses > 0 { Task { await fillCourseHeights() } }
        // Asking for maps changes nothing the calendar shows; courses do (MAC-108).
        guard summary.changesWhatIsShown else { return }
        guard case .ready(let viewModel) = state else { return }
        guard summary.profileChanged, let model = try? await makeModel() else {
            await viewModel.load(asOf: today)
            return
        }
        let next = calendarViewModel(on: model, today: today)
        await next.show(monthOf: viewModel, asOf: today)
        state = .ready(next)
    }
}
