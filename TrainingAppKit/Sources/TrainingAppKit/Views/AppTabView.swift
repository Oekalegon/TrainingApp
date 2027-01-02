import SwiftUI
import TrainingCore
import MapLibrary

/// The app's top-level screen (design doc §2.0): a bottom tab bar switching between the Dashboard (IOS-109), the
/// micro-cycle view ("Calendar"), the maps ("Map") and "More" (IOS-112), which holds the training plans (MVP5-125), the
/// Workout Library (MVP2-21) and the athlete's settings — plus a search field on the Calendar tab (the Workout Library has its own) that searches workout
/// templates, planned workouts and activities as the athlete types.
///
/// Owns the single `MicroCycleViewModel` for the app's lifetime so the tabs share it: `MicroCycleView` reads
/// it directly, and `MoreView` reads it via `MicroCycleViewModel.athleteViewModel` — that coupling is
/// why `MicroCycleViewModel` is constructed once here rather than inside `MicroCycleView` itself.
///
/// Also puts the next 7 days of planned workouts on the Watch each time the app becomes active
/// (MVP2-55, ``WatchScheduleSync``), and opens the More tab's Apple Watch synchronisation screen
/// when the week view's Watch permission banner asks for it (MVP2-117, MVP2-123).
public struct AppTabView: View {
    /// The app's tabs, for `TabView`'s selection.
    private enum AppTab: Hashable {
        case dashboard
        case week
        case map
        case more
    }

    @State private var viewModel: MicroCycleViewModel
    /// The Workout Library's view model (MVP2-21), kept for the app's lifetime so its plan counts
    /// survive switching tabs.
    @State private var libraryViewModel: WorkoutLibraryViewModel
    /// The search results' view model (MVP2-21); shares the library's so both show the same counts.
    @State private var searchViewModel: SearchViewModel
    /// The visible tab. Kept so the week view's Watch permission banner (MVP2-117) can open the
    /// More tab; not remembered across launches.
    @State private var selectedTab = AppTab.dashboard
    /// The More tab's pushed screens (MVP2-123), kept here so the Watch permission banner can open
    /// the Apple Watch synchronisation screen directly.
    /// A `NavigationPath`, not `[MoreRoute]`: with a path of one type, the screens pushed with values of other types (the
    /// Workout Library's kind ▸ folder ▸ template) are kept off it, and only the first of those levels pushes.
    @State private var morePath = NavigationPath()
    /// The tab bar's search field (MVP2-21).
    @State private var searchText = ""
    @Environment(\.activityMapTypes) private var activityMapTypes
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    private let watchSync: WatchScheduleSync?
    private let watchZoneSync: WatchZoneSync?
    private let watchCues: WatchCueSync?
    private let watchScreens: WatchScreenSetSync?
    private let mapLibrary: MapLibrary?
    /// For the route on the map in every activity screen (MVP4-109). Made once: a new one on every render would
    /// redraw the open sheet.
    @State private var activityRouteSource: ActivityRouteSource?
    /// The place each activity started, under its name on the activity screen (IOS-118); with the routes, since it is
    /// found from the route's start. Made once, so lookups in flight and the names found are shared.
    @State private var activityPlaceNames: ActivityPlaceNames?
    /// The town and country each course starts in, for its own screen (APP-88).
    @State private var courseLocations: ActivityPlaceNames? = ActivityPlaceNames(
        lookup: ActivityPlaceNames.appleWithCountry, file: ActivityPlaceNames.courseLocationsFile)
    /// The planned workouts' forecasts (IOS-169), from WeatherKit. Made once, so a forecast is kept for its hour.
    @State private var plannedForecasts: PlannedForecasts? = Self.makeForecasts()
    private let macUpload: MacUploadViewModel?
    private let workoutInspector: (any WorkoutInspecting)?
    /// The new-workout notification (IOS-174); `nil` posts none and hides its switch.
    private let workoutNotifier: NewWorkoutNotifier?
    /// Where a tapped new-workout notification leaves its activity (IOS-174).
    @State private var notificationRouter = WorkoutNotificationRouter.shared
    /// The activity of a tapped notification, for the Dashboard to push.
    @State private var notifiedActivity: Activity?

    /// - Parameters:
    ///   - model: The app's training model.
    ///   - refresher: Imports activities from HealthKit.
    ///   - watchSync: Run on launch and every time the app becomes active again; `nil` skips it.
    ///   - watchZoneSync: Sends the athlete's heart-rate zones to the Watch app when the app becomes
    ///     active and when they change (WATCH-102); `nil` skips it.
    ///   - watchCues: The settings for the watch's sound and haptics (WATCH-107), sent when the app
    ///     becomes active and when changed; `nil` hides them.
    ///   - watchScreens: The athlete's run screens for the watch (WATCH-109), sent when the app becomes
    ///     active and when changed; `nil` skips it.
    ///   - mapLibrary: The maps on the phone (MVP4-101): the Map tab, the activity screen's route, the maps fetched from
    ///     the Mac, and More ▸ Map Data and Developer ▸ Maps on This Phone (IOS-113); `nil` hides all of them.
    ///   - iCloud: Looks up the iCloud account, for the first-run introduction and the warning banner
    ///     (MVP2-147); `nil` never warns.
    ///   - workoutInspector: Reads what HealthKit recorded for recent workouts, for the Developer
    ///     screen (MVP2-146 spike); `nil` hides it.
    ///   - macUpload: The link with the Mac app (MAC-102): checked when the app is opened and when new
    ///     workouts arrived, asking before it uploads them (MAC-103); `nil` hides it.
    ///   - workoutNotifier: Posts a notification for each workout that arrives in the background (IOS-174); told
    ///     here what was imported while the app is open, so that doesn't notify. `nil` hides its switch.
    public init(
        model: TrainingModel, refresher: any ActivityRefreshing, watchSync: WatchScheduleSync? = nil,
        watchZoneSync: WatchZoneSync? = nil, watchCues: WatchCueSync? = nil, watchScreens: WatchScreenSetSync? = nil, mapLibrary: MapLibrary? = nil, iCloud: (any ICloudAccountChecking)? = nil, workoutInspector: (any WorkoutInspecting)? = nil,
        macUpload: MacUploadViewModel? = nil, workoutNotifier: NewWorkoutNotifier? = nil
    ) {
        let viewModel = MicroCycleViewModel(model: model, refresher: refresher, watchSync: watchSync, iCloud: iCloud)
        _viewModel = State(initialValue: viewModel)
        let libraryViewModel = viewModel.workoutLibraryViewModel()
        _libraryViewModel = State(initialValue: libraryViewModel)
        _searchViewModel = State(initialValue: viewModel.searchViewModel(library: libraryViewModel))
        self.watchSync = watchSync
        self.watchZoneSync = watchZoneSync
        self.watchCues = watchCues
        self.watchScreens = watchScreens
        self.mapLibrary = mapLibrary
        _activityRouteSource = State(initialValue: mapLibrary.map { library in
            ActivityRouteSource(
                library: library, supply: { macUpload?.isPaired == true ? .askedOfMac : .fixed },
                route: { try await model.route(activityID: $0) },
                // A map that isn't here is asked of the Mac the next time the two connect (MVP4-107).
                note: { await WantedMapBlocks.app.note($0) },
                // A course's map that isn't here is asked of the Mac at once (IOS-160).
                noteTiles: { tiles in
                    if await WantedMapBlocks.app.note(tiles: tiles) { await macUpload?.check() }
                },
                fallback: Self.sampleRoute(in: model))
        })
        _activityPlaceNames = State(initialValue: mapLibrary.map { _ in
            ActivityPlaceNames(lookup: ActivityPlaceNames.apple, file: ActivityPlaceNames.defaultFile)
        })
        self.workoutInspector = workoutInspector
        self.macUpload = macUpload
        self.workoutNotifier = workoutNotifier
    }

    /// Records what was imported while the app is open, so it doesn't notify later, and asks for permission once
    /// Health is connected and the introduction is over: with the app in use, not out of nowhere at first launch.
    private func noteWorkoutsSeen() {
        guard let workoutNotifier, scenePhase == .active else { return }
        Task {
            await workoutNotifier.check(asOf: .now, isInBackground: false)
            if !viewModel.onboarding.showsOnboarding, !viewModel.hasNoActivities {
                await workoutNotifier.requestPermissionIfNeeded()
            }
        }
    }

    /// Opens a tapped notification's activity on the Dashboard (IOS-174).
    private func openNotifiedActivity(_ id: UUID?) {
        guard let id else { return }
        notificationRouter.pendingActivityID = nil
        Task {
            guard let activity = try? await viewModel.model.stores.activityStore.activity(id: id) else { return }
            selectedTab = .dashboard
            notifiedActivity = activity
        }
    }

    /// A made-up route for an outdoor activity without one, in the simulator only (IOS-149); `nil` everywhere else.
    private static func sampleRoute(in model: TrainingModel) -> (@MainActor (UUID) -> ActivityRoute?)? {
        #if DEBUG && targetEnvironment(simulator)
        return { id in SampleRoute.fallback(for: model.activities.first { $0.id == id }, stored: nil) }
        #else
        return nil
        #endif
    }

    /// Opens the More tab's Apple Watch synchronisation screen: the Watch permission banner's button, on the Dashboard
    /// and the week screen (IOS-116).
    private func showWatchSettings() {
        morePath = NavigationPath(MoreRoute.watchSettings)
        selectedTab = .more
    }

    /// The search results, laid over a tab while its search field is in use (MVP2-145).
    private var searchResultsView: SearchView {
        SearchView(viewModel: searchViewModel, microCycleViewModel: viewModel, query: searchText)
    }

    public var body: some View {
        // Read once per render, not once for the badge and again for MoreView's own copy:
        // `TrainingModel.overlapAdvice` reruns `ActivityOverlapChecker.findOverlaps(in:)` on every
        // access (its own doc comment asks SwiftUI `body` callers to cache it), and
        // `overlapReviewItems` derives from exactly that.
        let overlapReviewItems = viewModel.overlapReviewItems

        TabView(selection: $selectedTab) {
            Tab("Dashboard", systemImage: "rectangle.grid.2x2", value: AppTab.dashboard) {
                DashboardView(viewModel: viewModel, onShowWatchSettings: showWatchSettings, openedActivity: $notifiedActivity)
            }

            Tab("Calendar", systemImage: "calendar", value: AppTab.week) {
                MicroCycleView(viewModel: viewModel, onShowWatchSettings: showWatchSettings)
                .searchResults(searchResultsView, text: $searchText)
            }

            if let mapLibrary {
                Tab("Map", systemImage: "map", value: AppTab.map) {
                    MapTabView(library: mapLibrary, model: viewModel.model)
                }
            }

            Tab("More", systemImage: "ellipsis", value: AppTab.more) {
                MoreView(
                    viewModel: viewModel.athleteViewModel,
                    libraryViewModel: libraryViewModel,
                    searchViewModel: searchViewModel,
                    microCycleViewModel: viewModel,
                    path: $morePath,
                    isResyncing: viewModel.isResyncing,
                    onResync: { Task { await viewModel.resyncActivities() } },
                    isDeduplicating: viewModel.isDeduplicating,
                    onDeduplicate: { Task { await viewModel.deduplicateActivities() } },
                    isRefreshing: viewModel.isRefreshing,
                    hasNoActivities: viewModel.hasNoActivities,
                    onImport: { Task { await viewModel.refresh() } },
                    onConnectHealth: { Task { await viewModel.connectHealthData() } },
                    overlapReviewItems: overlapReviewItems,
                    athleteTimeZone: viewModel.athleteTimeZone,
                    watchSync: watchSync,
                    watchCues: watchCues,
                    watchScreens: watchScreens,
                    mapLibrary: mapLibrary,
                    macUpload: macUpload,
                    workoutInspector: workoutInspector,
                    workoutNotifier: workoutNotifier
                )
            }
            // Same live count `OverlapWarningBanner` shows on the More screen itself (MVP1-67)
            // — both update together whenever an overlap is resolved, since they read the same
            // `MicroCycleViewModel.overlapReviewItems`. `.badge(0)` hides the badge on its own, so no
            // extra `nil`-vs-count branch is needed here.
            .badge(overlapReviewItems.count)
        }
        // The athlete changed their heart-rate settings: the Watch app's zones follow (WATCH-102).
        .onChange(of: viewModel.currentHeartRateZoneSettings) { _, settings in
            watchZoneSync?.sync(settings: settings)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { macUpload?.appWasClosed() }
            guard phase == .active else { return }
            Task { await macUpload?.check() }
            watchSync?.requestSync()
            watchCues?.sync()
            watchScreens?.sync()
            watchZoneSync?.sync(settings: viewModel.currentHeartRateZoneSettings)
            // The athlete may have signed in to iCloud in Settings meanwhile (MVP2-147).
            Task { await viewModel.onboarding.refreshICloudStatus() }
            // Whether the athlete was never asked to allow distance (MVP2-146).
            Task { await viewModel.refreshHealthAccessStatus() }
            noteWorkoutsSeen()
        }
        // The first load tells whether Health is connected, which the permission question waits for (IOS-174).
        .onChange(of: viewModel.hasNoActivities) { _, _ in noteWorkoutsSeen() }
        .onChange(of: viewModel.onboarding.showsOnboarding) { _, _ in noteWorkoutsSeen() }
        // A tapped new-workout notification (IOS-174), also one that launched the app.
        .onChange(of: notificationRouter.pendingActivityID, initial: true) { _, id in openNotifiedActivity(id) }
        // First launch (MVP2-147): shown over everything, only once the first load says Health was
        // never connected. Not available on macOS, where a sheet stands in.
        .modifier(OnboardingPresentation(
            isPresented: viewModel.onboarding.showsOnboarding,
            content: {
                OnboardingView(
                    viewModel: viewModel.onboarding,
                    isConnecting: viewModel.isRefreshing,
                    onConnectHealth: { await viewModel.connectHealthData() },
                    onOpenSettings: { SystemSettings.url.map { openURL($0) } }
                )
            }
        ))
        // A plan made or moved on another device arrived through iCloud (MAC-100): reload, and have the
        // Watch follow.
        .onCloudImport {
            Task {
                await viewModel.load()
                watchSync?.requestSync()
            }
        }
        // A workout imported in the background (MVP2-121) already synced the Watch; the caches are
        // this view model's own.
        .onReceive(NotificationCenter.default.publisher(for: .trainingAppDidImportWorkouts)) { _ in
            Task {
                await viewModel.activitiesImportedElsewhere()
                // Also posted while the app is in the background, where nothing can be asked.
                if scenePhase == .active { await macUpload?.check() }
            }
        }
        // The background route catch-up stored routes (MAC-108): offer them to the Mac.
        .onReceive(NotificationCenter.default.publisher(for: .trainingAppDidFindRoutes)) { _ in
            if scenePhase == .active { Task { await macUpload?.check() } }
        }
        // The background series backfill filled in power, cadence or elevation (IOS-128): the Mac's copies of recent
        // workouts are out of date.
        .onReceive(NotificationCenter.default.publisher(for: .trainingAppDidFillSeries)) { _ in
            if scenePhase == .active { Task { await macUpload?.check() } }
        }
        // An import in the app has ended: it may have brought workouts the Mac doesn't have.
        .onChange(of: viewModel.isRefreshing) { _, isRefreshing in
            if !isRefreshing, scenePhase == .active { Task { await macUpload?.check() } }
            if !isRefreshing { noteWorkoutsSeen() }
        }
        // Map types are saved with the workouts, so the Mac draws them the same way (IOS-149).
        .task { await viewModel.savesMapTypes(in: activityMapTypes) }
        // A workout was edited, or its plan linked or unlinked: the Mac's copy is out of date (MAC-103).
        .onChange(of: viewModel.activityChanges) { _, _ in
            if scenePhase == .active { Task { await macUpload?.check() } }
        }
        // Blocks fetched from the Mac join the one map (MVP4-106); also at launch, for what an earlier run fetched.
        .onChange(of: macUpload?.mapsRevision, initial: true) { _, _ in
            if let mapLibrary { macUpload?.maps?.show(in: mapLibrary) }
        }
        // A course was added, changed or deleted here (IOS-160): the Mac gets it at once, and builds its map first.
        .onChange(of: viewModel.model.courses, initial: true) { _, courses in
            let canCheck = scenePhase == .active
            Task { await macUpload?.coursesChanged(courses, canCheck: canCheck) }
        }
        // Courses came from the Mac, or were deleted there (MAC-108): the lists and the plans' cards read them.
        .onChange(of: macUpload?.coursesRevision) { _, _ in
            Task { await viewModel.load() }
        }
        // Height grids came from the Mac (IOS-163), or are here from before: courses without heights get them.
        .onChange(of: macUpload?.heightsRevision, initial: true) { _, _ in
            Task {
                await HeightLookup.app.reload()
                // The maps draw the land again with the new grids (IOS-165).
                MapTerrainState.shared.heightsChanged()
                await CourseHeights.fillAll(in: viewModel.model, lookup: .app)
            }
        }
        .modifier(MacUploadPresentation(viewModel: macUpload))
        .modifier(NewActivityPresentation(viewModel: viewModel))
        .environment(\.activityRouteSource, activityRouteSource)
        .environment(\.activityPlaceNames, activityPlaceNames)
        .environment(\.courseLocations, courseLocations)
        .environment(\.plannedForecasts, plannedForecasts)
    }

    /// WeatherKit's forecasts where the framework is; none elsewhere.
    private static func makeForecasts() -> PlannedForecasts? {
        #if canImport(WeatherKit) && os(iOS)
        PlannedForecasts(source: WeatherKitForecaster())
        #else
        nil
        #endif
    }
}

/// Gives a tab the search field and lays the search results over it while the field is in use
/// (MVP2-145, MVP2-150).
///
/// Applied to the Calendar tab, not to the tab view, so the other tabs have no field. The overlay goes before `.searchable` because `isSearching` is only set
/// inside the view `.searchable` is attached to.
struct SearchableTab: ViewModifier {
    let results: SearchView
    @Binding var text: String

    func body(content: Content) -> some View {
        content
            .overlay { Results(results: results) }
            .searchable(text: $text, prompt: "Workouts and Activities")
    }

    private struct Results: View {
        @Environment(\.isSearching) private var isSearching
        let results: SearchView

        var body: some View {
            if isSearching { results }
        }
    }
}

extension View {
    func searchResults(_ results: SearchView, text: Binding<String>) -> some View {
        modifier(SearchableTab(results: results, text: text))
    }
}
