import ImageIO
import SwiftUI
import TrainingCore
import MapLibrary

/// The More tab (MVP2-123, IOS-112, design doc §2.3 and `docs/design/ios-redesign.md`): the avatar and name, the
/// live overlap warning, and a settings-style list in four groups, each row opening its own screen:
/// Training (Plans, Workout Library), General (Personal Information, Heart Rate Zones, Pace Zones, Calendar),
/// Integrations (Apple Health, Apple Watch, Mac) and, last, Map Data and Developer. The screens it opens edit the profile where
/// the athlete knows better than Health (MVP2-132); this list itself only navigates.
///
/// The `NavigationStack`'s path is owned by `AppTabView` (``path``), so the week view's Watch
/// permission banner can open the Apple Watch synchronisation screen directly
/// (``MoreRoute/watchSettings``). The overlap warning stays on this list, not inside a group, so
/// it's visible whenever the tab is (MVP1-67).
struct MoreView: View {
    let viewModel: AthleteViewModel
    /// The Workout Library's view model, kept by `AppTabView` so its plan counts survive leaving the tab (MVP2-21).
    let libraryViewModel: WorkoutLibraryViewModel
    /// The Workout Library's search (IOS-114).
    let searchViewModel: SearchViewModel
    /// The week view model the screens' edits go through (MVP2-132).
    let microCycleViewModel: MicroCycleViewModel
    /// The screens currently pushed, owned by `AppTabView`.
    @Binding var path: [MoreRoute]
    let isResyncing: Bool
    let onResync: () -> Void
    let isDeduplicating: Bool
    let onDeduplicate: () -> Void
    /// Backs the Apple Health screen: an import is running, no activity was ever imported, and the
    /// two actions it offers.
    let isRefreshing: Bool
    let hasNoActivities: Bool
    let onImport: () -> Void
    let onConnectHealth: () -> Void
    /// Every activity currently worth reviewing for an overlap issue (MVP1-67), live from
    /// `MicroCycleViewModel.overlapReviewItems` — backs both ``OverlapWarningBanner`` (shown just below
    /// the avatar) and the review sheet it opens.
    let overlapReviewItems: [OverlapReviewItem]
    let athleteTimeZone: TimeZone
    let activityDetailViewModel: (Activity) -> ActivityDetailViewModel
    let onResolveOverlap: (UUID) async -> Void
    let onDeleteActivity: (Activity) async -> Void
    /// Join actions for the detail sheet (MVP1-80) — see `ActivityDetailView`.
    let onJoinActivities: (Activity, Activity) async -> Bool
    let onUnjoinActivity: (Activity) async -> Bool
    let loadJoinedComponents: (Activity) async -> [Activity]
    let onLinkPlan: (Activity, UUID) async -> Bool
    let onUnlinkPlan: (Activity) async -> Bool
    let onSetActivitySport: (Activity, Sport, Venue?) async -> Bool
    /// Backs the Apple Watch screens (MVP2-117); `nil` where WorkoutKit isn't available, which hides
    /// the Apple Watch row.
    let watchSync: WatchScheduleSync?
    /// The settings for the watch's alerts (WATCH-107), shown on the synchronisation screen.
    var watchCues: WatchCueSync?
    /// The athlete's run screens for the watch (WATCH-134).
    var watchScreens: WatchScreenSetSync?
    /// The maps on the phone (MVP4-101), listed on the Developer screen; `nil` hides them there and the Map Data row.
    var mapLibrary: MapLibrary?
    /// The link with the Mac app (MAC-102); `nil` hides the Mac row.
    var macUpload: MacUploadViewModel?
    /// Reads what HealthKit recorded for recent workouts, for the Developer screen (MVP2-146 spike).
    var workoutInspector: (any WorkoutInspecting)?
    /// Whether the overlap-review sheet (MVP1-67), opened by tapping ``OverlapWarningBanner``, is
    /// presented.
    @State private var isShowingOverlapReview = false
    /// Set by a row tap in the overlap-review sheet, then consumed by that sheet's `onDismiss` to
    /// open `selectedActivity`'s own detail sheet — chained this way (rather than presenting the
    /// detail sheet directly from on top of the review sheet) since SwiftUI only reliably supports
    /// one sheet on a view at a time. Same pattern `MicroCycleView` used before this moved here.
    @State private var pendingOverlapActivity: Activity?
    /// The activity currently shown in the detail sheet, or `nil` when none is presented.
    @State private var selectedActivity: Activity?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    VStack(spacing: 8) {
                        AvatarView(initials: viewModel.initials, imageData: viewModel.avatarImageData)
                        Text(viewModel.displayName)
                            .font(.title3.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .accessibilityElement(children: .combine)
                }

                // Live, not dismissible (MVP1-67) — always visible while any overlap is
                // outstanding, so it can never go stale the way the old post-import banner could.
                if !overlapReviewItems.isEmpty {
                    Section {
                        OverlapWarningBanner(count: overlapReviewItems.count) {
                            isShowingOverlapReview = true
                        }
                    }
                    .listRowBackground(Color.orange.opacity(0.15))
                }

                Section("Training") {
                    MoreRouteRow(route: .plans)
                    MoreRouteRow(route: .workoutLibrary)
                }

                Section("General") {
                    MoreRouteRow(route: .personalInformation)
                    MoreRouteRow(route: .heartRateZones)
                    MoreRouteRow(route: .paceZones)
                    MoreRouteRow(route: .calendar)
                }

                Section("Integrations") {
                    MoreRouteRow(route: .appleHealth)
                    if watchSync != nil { MoreRouteRow(route: .appleWatch) }
                    if macUpload != nil { MoreRouteRow(route: .mac) }
                }

                Section {
                    if mapLibrary != nil { MoreRouteRow(route: .mapData) }
                    MoreRouteRow(route: .developer)
                }
            }
            .navigationTitle("More")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .navigationDestination(for: MoreRoute.self) { route in
                destination(for: route)
            }
            .sheet(item: $selectedActivity) { activity in
                // Its own NavigationStack: a sheet doesn't inherit the presenting view's
                // navigation bar. Same pattern as MicroCycleView's own activity detail sheet.
                NavigationStack {
                    ActivityDetailView(
                        viewModel: activityDetailViewModel(activity),
                        onResolveOverlap: { id in await onResolveOverlap(id) },
                        onDelete: { await onDeleteActivity(activity) },
                        onJoin: { other in await onJoinActivities(activity, other) },
                        onUnjoin: { await onUnjoinActivity(activity) },
                        loadComponents: { await loadJoinedComponents(activity) },
                        onLinkPlan: { await onLinkPlan(activity, $0) },
                        onUnlinkPlan: { await onUnlinkPlan(activity) },
                        onSetSport: { await onSetActivitySport(activity, $0, $1) }
                    )
                }
                .baseInterfaceLevel()
            }
            // Opens `pendingOverlapActivity`'s own detail sheet only once this one has actually
            // finished dismissing — see that property's own doc comment for why this two-step
            // handoff, rather than presenting straight from on top of this sheet.
            .sheet(
                isPresented: $isShowingOverlapReview,
                onDismiss: {
                    if let pendingOverlapActivity {
                        selectedActivity = pendingOverlapActivity
                        self.pendingOverlapActivity = nil
                    }
                }
            ) {
                NavigationStack {
                    OverlapReviewView(
                        items: overlapReviewItems,
                        timeZone: athleteTimeZone,
                        onSelect: { activity in
                            pendingOverlapActivity = activity
                            isShowingOverlapReview = false
                        }
                    )
                }
                .baseInterfaceLevel()
            }
        }
    }

    /// The screen `route` opens.
    @ViewBuilder
    private func destination(for route: MoreRoute) -> some View {
        switch route {
        case .plans:
            PlansView(microCycleViewModel: microCycleViewModel)
        case .workoutLibrary:
            WorkoutLibraryView(viewModel: libraryViewModel, searchViewModel: searchViewModel, microCycleViewModel: microCycleViewModel)
        case .personalInformation:
            PersonalInformationView(viewModel: viewModel, microCycleViewModel: microCycleViewModel)
        case .heartRateZones:
            HeartRateZonesView(viewModel: viewModel, microCycleViewModel: microCycleViewModel, showsHealthKitSwitch: !hasNoActivities)
        case .paceZones:
            PaceZonesView(viewModel: viewModel, microCycleViewModel: microCycleViewModel)
        case .mac:
            if let macUpload { MacConnectionView(viewModel: macUpload) }
        case .appleHealth:
            AppleHealthView(
                isRefreshing: isRefreshing, hasNoActivities: hasNoActivities,
                onImport: onImport, onConnect: onConnectHealth
            )
        case .appleWatch:
            AppleWatchView(showsAlerts: watchCues != nil, showsScreens: watchScreens != nil)
        case .synchronisation:
            if let watchSync {
                WatchSynchronisationView(sync: watchSync)
            }
        case .watchAlerts:
            if let watchCues {
                WatchAlertsView(cues: watchCues)
            }
        case .watchScreens:
            if let watchScreens {
                WatchScreensView(screens: watchScreens, model: microCycleViewModel.model)
            }
        case .mapData:
            if mapLibrary != nil { MapDataView() }
        case .calendar:
            CalendarSettingsView(viewModel: viewModel, microCycleViewModel: microCycleViewModel)
        case .developer:
            DeveloperView(
                isResyncing: isResyncing, onResync: onResync,
                isDeduplicating: isDeduplicating, onDeduplicate: onDeduplicate,
                workoutInspector: workoutInspector,
                mapLibrary: mapLibrary
            )
        }
    }
}

/// A list row that pushes `route`: its icon and title.
struct MoreRouteRow: View {
    let route: MoreRoute

    var body: some View {
        NavigationLink(value: route) {
            // The icon in the primary color (white in dark mode), not the accent color, without a tinted tile (IOS-112).
            Label {
                Text(route.title)
            } icon: {
                Image(systemName: route.systemImage).foregroundStyle(.primary)
            }
        }
    }
}

/// The athlete's avatar (MVP2-132): the picture they chose, cropped to a circle, or their initials on
/// blue when there's none or it can't be decoded.
struct AvatarView: View {
    let initials: String
    /// The picked picture as encoded image data, if any.
    var imageData: Data?

    var body: some View {
        Group {
            if let image = decodedImage {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Text(initials)
                    .font(.title.bold())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.blue)
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var decodedImage: CGImage? {
        guard let imageData, let source = CGImageSourceCreateWithData(imageData as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
