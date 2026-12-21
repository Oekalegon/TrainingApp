import SwiftUI
import TrainingCore

/// The activity detail screen (design doc §2.2, IOS-118): the route on a map at the top (MVP4-109), or the sport's
/// header without a route; the name with the sport, place and date; the overlap card (IOS-121); the details grid;
/// then the planned workout card, the joined card, and the elevation, heart rate, pace, splits, power (IOS-131) and running
/// dynamics cards. Edit (with Undo Join), the
/// plan link and Delete are in the ⋯ menu (IOS-119).
struct ActivityDetailView: View {
    let viewModel: ActivityDetailViewModel
    /// Runs `MicroCycleViewModel.resolveOverlap(deleting:)` for the given activity id (MVP1-63) —
    /// ``ActivityDetailScreen`` supplies this. `async` so it can be awaited before dismissing: whichever
    /// side of `viewModel.overlapContext` the athlete picks to delete, the screen should only close
    /// once the delete has actually happened, not the instant the button is tapped.
    let onResolveOverlap: (UUID) async -> Void
    /// Runs `MicroCycleViewModel.deleteActivity(_:asOf:)` (MVP1-65) — the ⋯ menu's "Delete
    /// Activity" action, gated behind `isShowingDeleteConfirmation`'s alert. `async` for
    /// the same reason as `onResolveOverlap`: the caller awaits it before dismissing, rather than
    /// firing a detached `Task` and dismissing immediately regardless of whether the delete has
    /// actually run yet. Independent of `onResolveOverlap`: always available, not just when
    /// `viewModel.overlapContext` flags an issue.
    let onDelete: () async -> Void
    /// Runs `MicroCycleViewModel.joinActivities(_:with:)` with the other piece of a
    /// ``OverlapRecommendation/join`` pair (MVP1-80). The screen stays and shows the joined activity (IOS-121).
    /// Returns whether the join happened; a message is shown when it didn't.
    let onJoin: (Activity) async -> Bool
    /// Runs `MicroCycleViewModel.unjoinActivity(_:)` for this (joined) activity (MVP1-80), from the Edit screen. The sheet and
    /// the screen close when it returns `true`; otherwise the sheet stays open with a message.
    let onUnjoin: () async -> Bool
    /// Runs `MicroCycleViewModel.dismissOverlap(_:with:)` (IOS-121); `false` when it couldn't be stored.
    let onDismissOverlap: (Activity) async -> Bool
    /// Loads the pieces this activity was joined from — empty for an ordinary activity — for the
    /// joined card (MVP1-80).
    let loadComponents: () async -> [Activity]
    /// Runs `MicroCycleViewModel.linkActivity(_:toPlan:)` for the given plan id (MVP2-42) — also used to
    /// confirm the current match. Returns whether it was done; a message is shown when it wasn't. From the suggestion
    /// card the screen stays, from the ⋯ menu and the plan rows it closes.
    let onLinkPlan: (UUID) async -> Bool
    /// Runs `MicroCycleViewModel.unlinkActivity(_:)` (MVP2-42); same contract.
    let onUnlinkPlan: () async -> Bool
    /// Runs `MicroCycleViewModel.editActivity(_:with:)` (IOS-119); returns whether it was saved. The screen's parent
    /// gives it the changed view model.
    let onEdit: (ActivityEdit) async -> Bool
    /// Loads the athlete's own tags for the Edit screen (IOS-120).
    var loadOwnTags: () async -> [ActivityTag] = { [] }
    /// Makes a course of the activity's track (IOS-164); no "Save as Course" without it.
    var courses: CoursesViewModel?
    /// Reads the other times the linked plan's template was done (IOS-134); `nil` when there are none to show.
    var loadProgression: () async -> TemplateProgressResult? = { nil }
    @Environment(\.dismiss) private var dismiss
    /// The pieces this activity was joined from, loaded once by `.task`; empty for an ordinary one.
    @State private var components: [Activity] = []
    /// The map of the route, made by `.task`; `nil` for a workout without a route (MVP4-109).
    @State private var routeMap: RouteMapViewModel?
    /// The height of the name and the lines under it, which ``ActivityHeader`` measures.
    @State private var headerNameHeight = 90.0
    /// The height of the bars over the header's picture, which ``ActivityHeaderBackdrop`` measures.
    @State private var headerTop = 0.0
    /// Where the activity started, such as "Utrecht", found by `.task` from the route's start (IOS-118).
    @State private var placeName: String?
    @Environment(\.activityPlaceNames) private var placeNames
    @State private var isShowingRouteMap = false
    /// Whether the heart rate detail screen (IOS-123) is pushed.
    @State private var isShowingHeartRate = false
    @State private var isShowingPace = false
    /// Whether the elevation detail screen (IOS-130) is pushed.
    @State private var isShowingElevation = false
    @State private var isShowingRunningDynamics = false
    @State private var isShowingPower = false
    /// The best effort marked on the pace chart (IOS-140).
    @State private var highlightedEffort: BestEffortDistance?
    /// The planned step highlighted from the table under the step bars.
    @State private var highlightedStep: Int?
    /// Whether the planned workout detail screen (IOS-126) is pushed.
    @State private var isShowingPlan = false
    /// The other times the plan's template was done, read by `.task` (IOS-134); `nil` until then and without a template.
    @State private var progression: TemplateProgressResult?
    /// Whether `.task` has looked for a route: until then there is no header and the title bar stays empty, so the
    /// name doesn't jump from one header into the other.
    @State private var hasLookedForRoute = false
    /// Whether the name over the header has scrolled away, so the title bar takes it over.
    @State private var isHeaderScrolledAway = false
    @Environment(\.activityRouteSource) private var routeSource
    /// Set when a join, an undo or a dismissed warning failed, so the screen says so rather than looking as if it
    /// had worked.
    @State private var overlapFailureMessage: String?
    /// Set when a link/unlink was refused, for the same reason as `overlapFailureMessage`.
    @State private var planLinkFailureMessage: String?
    /// Whether the Edit screen (IOS-119) is up.
    @State private var isEditing = false
    @Environment(\.activityMapTypes) private var activityMapTypes
    /// Whether the "Delete Activity?" confirmation alert (MVP1-65) is presented — a destructive,
    /// irreversible-from-the-UI action, so it's never triggered directly from the menu.
    @State private var isShowingDeleteConfirmation = false

    private var dateFormat: Date.FormatStyle {
        var format = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).hour().minute()
        format.timeZone = viewModel.timeZone
        return format
    }

    /// The screen's list from the header to the plan-link suggestion. The list is built in three parts so that no one expression holds all of it; the pace and planned-workout step views are named types of their own (``ActivityPaceSections``, ``ActivityStepBars``), which keeps the list's type short (IOS-133).
    @ViewBuilder
    private var topSections: some View {
        if let headerPicture {
            ActivityHeader(
                name: viewModel.title, place: placeName, sport: viewModel.headerSport(currentSport, venue: currentVenue), sportTint: viewModel.intensity?.tint,
                date: viewModel.activity.start.formatted(dateFormat), tags: viewModel.tags, weather: viewModel.weatherLine(sport: currentSport, venue: currentVenue), picture: headerPicture, top: headerTop,
                nameHeight: $headerNameHeight
            ) {
                isShowingRouteMap = true
            }
        }

        if let overlapContext = viewModel.overlapContext {
            Section {
                ActivityOverlapCard(
                    thisActivity: viewModel.activity,
                    context: overlapContext,
                    timeZone: viewModel.timeZone,
                    onResolve: { id in
                        Task {
                            await onResolveOverlap(id)
                            dismiss()
                        }
                    },
                    onJoin: {
                        overlapFailureMessage = nil
                        Task {
                            // The screen stays, now showing the joined activity (IOS-121).
                            if !(await onJoin(overlapContext.otherActivity)) {
                                overlapFailureMessage = "These activities couldn't be joined."
                            }
                        }
                    },
                    onDismiss: {
                        overlapFailureMessage = nil
                        Task {
                            if !(await onDismissOverlap(overlapContext.otherActivity)) {
                                overlapFailureMessage = "The warning couldn't be dismissed."
                            }
                        }
                    }
                )
            }
            .listRowBackground(Color.yellow)
        }

        if let overlapFailureMessage {
            Text(overlapFailureMessage).foregroundStyle(.red)
        }

        // A link from the ⋯ menu can fail where no suggestion card or plan rows are there to say so.
        if let planLinkFailureMessage, !showsPlanLinkFailureBelow {
            Text(planLinkFailureMessage).foregroundStyle(.red)
        }

        ActivityDetailsGrid(
            figures: viewModel.figures(sport: currentSport), footnote: viewModel.loadFootnote,
            shoeName: viewModel.shoeName)

        if let notes = viewModel.activity.notes {
            Section("Notes") {
                Text(notes)
            }
        }

        // With a planned workout card the link's controls sit under it; without one, they are a section of their own.
        if let planLinkContext = viewModel.planLinkContext, planLinkContext.linkedPlan != nil, viewModel.planComparison == nil {
            planLinkSection(planLinkContext)
        }

        if let message = viewModel.fieldTestFailureMessage {
            Section {
                Label {
                    Text(message)
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                }
            } header: {
                Text("Field Test")
            }
        }

        if let suggestion = viewModel.planLinkContext?.suggestion {
            Section {
                ActivityPlanSuggestionCard(
                    title: suggestion.title, extent: extentText(suggestion.extent),
                    isExtentEstimated: suggestion.isExtentEstimated
                ) {
                    planLinkFailureMessage = nil
                    // The screen stays, and shows the planned workout card in this one's place.
                    Task {
                        if !(await onLinkPlan(suggestion.id)) {
                            planLinkFailureMessage = "The planned workout couldn't be changed."
                        }
                    }
                }
                if let planLinkFailureMessage {
                    Text(planLinkFailureMessage).foregroundStyle(.red)
                }
            } header: {
                detailTitle("Planned Workout")
            }
        }

    }

    /// The planned workout, joined parts, elevation and heart rate sections.
    @ViewBuilder
    private var middleSections: some View {
        // The planned workout card (IOS-126); the steps are on its detail screen.
        if let comparison = viewModel.planComparison {
            plannedWorkoutSection(comparison)
        }
        // The parts a joined activity was made from, after the planned workout card; undoing the join is in Edit.
        if !components.isEmpty {
            Section {
                ActivityJoinedCard(components: components, timeZone: viewModel.timeZone)
            }
        }
        // The elevation card (IOS-130), left out without elevation samples.
        if let elevation = viewModel.elevation {
            Section {
                ActivityElevationCard(viewModel: viewModel, elevation: elevation, measure: paceMeasure) {
                    isShowingElevation = true
                }
            } header: {
                detailTitle("Elevation")
            }
        }
        // The heart rate card (IOS-123) and the pace over time (MVP2-146), with a band for each recorded step, after
        // the planned workout card: a tap on a step of its detail screen highlights its span here.
        if let heartRate = viewModel.heartRate {
            Section {
                ActivityHeartRateCard(
                    viewModel: viewModel, heartRate: heartRate
                ) {
                    isShowingHeartRate = true
                }
            } header: {
                detailTitle("Heart Rate")
            }
        }
    }

    /// The pace, power and running dynamics sections.
    @ViewBuilder
    private var bottomSections: some View {
        if viewModel.chartData.hasPace, let measure = paceMeasure {
            ActivityPaceSections(
                viewModel: viewModel, measure: measure, sport: currentSport, averageText: paceAverageText,
                highlightedEffort: $highlightedEffort) { isShowingPace = true }
        }
        // The power card (IOS-131), after pace: running power from the Watch, cycling power from a power meter.
        if let power = viewModel.power {
            Section {
                ActivityPowerCard(viewModel: viewModel, power: power) {
                    isShowingPower = true
                }
            } header: {
                detailTitle("Power")
            }
        }
        // The running dynamics card (IOS-132): cadence, ground contact time, vertical oscillation, step length and
        // vertical ratio, each left out without readings; at the bottom of the screen.
        if !viewModel.runningMetrics.isEmpty {
            Section {
                ActivityRunningDynamicsCard(viewModel: viewModel, metrics: viewModel.runningMetrics) {
                    isShowingRunningDynamics = true
                }
            } header: {
                // A ride has only its cadence.
                detailTitle(viewModel.runningMetrics.allSatisfy { $0.kind == .pedalCadence } ? "Cadence" : "Running Dynamics")
            }
        }
    }

    var body: some View {
        List {
            topSections
            middleSections
            bottomSections
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { moreMenu }
        }
        .sheet(isPresented: $isEditing) {
            ActivityEditSheet(
                edit: ActivityEdit(viewModel.activity, tags: viewModel.tags), defaultTitle: viewModel.defaultTitle,
                loadOwnTags: loadOwnTags, shoes: viewModel.shoes, onSave: onEdit,
                activityID: viewModel.activity.id, savedMapType: viewModel.activity.mapType, startedAtNight: viewModel.startedAtNight,
                hasRoute: routeMap != nil,
                joinedPartCount: components.count,
                onUndoJoin: {
                    if await onUnjoin() {
                        isEditing = false
                        dismiss()
                        return true
                    }
                    return false
                },
                loadMap: { await routeSource?.map(activityID: viewModel.activity.id, parts: components.map(\.id)) })
        }
        .navigationTitle(isTitleInBar ? viewModel.title : "")
        .modifier(ActivityHeaderBackdrop(
            picture: headerPicture, nameHeight: headerNameHeight, top: $headerTop, isScrolledAway: $isHeaderScrolledAway
        ))
        .navigationDestination(isPresented: $isShowingElevation) {
            if let elevation = viewModel.elevation {
                ActivityElevationDetailScreen(
                    viewModel: viewModel, elevation: elevation, routeMap: routeMap, measure: paceMeasure)
            }
        }
        .navigationDestination(isPresented: $isShowingRunningDynamics) {
            ActivityRunningDynamicsDetailScreen(viewModel: viewModel, metrics: viewModel.runningMetrics)
        }
        .navigationDestination(isPresented: $isShowingPower) {
            ActivityPowerDetailScreen(viewModel: viewModel)
        }
        .navigationDestination(isPresented: $isShowingHeartRate) {
            ActivityHeartRateDetailScreen(viewModel: viewModel)
        }
        .navigationDestination(isPresented: $isShowingPace) {
            if let measure = paceMeasure {
                ActivityPaceDetailScreen(
                    viewModel: viewModel, measure: measure, averageText: paceAverageText, system: .deviceDefault)
            }
        }
        .navigationDestination(isPresented: $isShowingPlan) {
            if let comparison = viewModel.planComparison {
                ActivityPlanDetailScreen(
                    viewModel: viewModel, comparison: comparison, measure: paceMeasure,
                    onUnlink: viewModel.planLinkContext?.linkedPlan == nil ? nil : { changePlanLink { await onUnlinkPlan() } })
            }
        }
        .navigationDestination(isPresented: $isShowingRouteMap) {
            if let routeMap {
                ActivityRouteMapScreen(line: routeMap.route, library: routeMap.library, supply: routeMap.supply)
            }
        }
        // Read again when the activity is linked to another plan or loses its link.
        .task(id: viewModel.planLinkContext?.linkedPlan?.id) {
            // The old plan's graphs go at once, and a read cancelled by a newer link never writes its result.
            progression = nil
            let result = await loadProgression()
            if !Task.isCancelled { progression = result }
        }
        .task {
            components = await loadComponents()
            // The task runs again on the way back from the full-screen map; the map already made is kept.
            if routeMap == nil, let routeSource {
                routeMap = await routeSource.map(activityID: viewModel.activity.id, parts: components.map(\.id))
            }
            hasLookedForRoute = true
            if placeName == nil, let placeNames, let start = routeMap?.route.points.first?.coordinate {
                let id = viewModel.activity.id
                placeName = placeNames.cachedName(activityID: id)
                if placeName == nil {
                    placeName = await placeNames.name(activityID: id, start: start)
                }
            }
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .modifier(CourseFromActivityAlerts(courses: courses))
        // Irreversible from the UI (MVP1-65) -- always confirmed, never triggered directly from
        // the menu.
        .alert("Delete Activity?", isPresented: $isShowingDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task {
                    await onDelete()
                    // Its map type is of no use any more.
                    activityMapTypes.forget(viewModel.activity.id)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        // Last, so that everything above sees it: the header's backdrop draws the route's map too, and a modifier placed before
        // it would not reach it (IOS-149).
        .environment(\.mapIsNight, viewModel.startedAtNight)
        .environment(\.activityMapType, activityMapTypes.type(for: viewModel.activity.id, saved: viewModel.activity.mapType))
    }

    /// Whether a section further down shows `planLinkFailureMessage`: the suggestion card, or a linked plan's rows.
    private var showsPlanLinkFailureBelow: Bool {
        viewModel.planComparison != nil || viewModel.planLinkContext?.linkedPlan != nil
            || viewModel.planLinkContext?.suggestion != nil
    }

    private var isTitleInBar: Bool {
        hasLookedForRoute && isHeaderScrolledAway
    }

    /// The route's map, or the sport's header without a route (IOS-118); `nil` until `.task` has looked for a route.
    private var headerPicture: ActivityHeaderPicture? {
        guard hasLookedForRoute else { return nil }
        if let routeMap { return .route(routeMap) }
        return .sport(
            symbolName: currentSport.symbolName(venue: currentVenue), tint: viewModel.intensity?.tint)
    }

    /// A section title with a chevron after it, for a card that opens a detail screen.
    private func detailTitle(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Text(title)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).accessibilityHidden(true)
        }
    }

    /// The "Planned Workout" section (MVP2-42) for a linked activity without a planned workout card: which plan this
    /// activity completed, with the means to confirm, change or undo that. Every action closes the screen on success.
    @ViewBuilder
    private func planLinkSection(_ context: PlanLinkContext) -> some View {
        Section {
            planLinkRows(context, isUnderCard: false)
            if let progression { TemplateProgressSection(result: progression) }
        } header: {
            Text("Planned Workout")
        }
    }

    /// The rows that confirm, change or undo the plan link. Under the planned workout card (`isUnderCard`), which already
    /// names the plan and whose detail screen has the unlink button, they are only those that confirm or change it.
    @ViewBuilder
    private func planLinkRows(_ context: PlanLinkContext, isUnderCard: Bool) -> some View {
        if let linked = context.linkedPlan {
            if !isUnderCard { LabeledContent("Completes", value: linked.title) }
            if context.isAmbiguous {
                Text("Other planned workouts that day fit about as well. Confirm this match or pick another.")
                    .foregroundStyle(.secondary)
                Button("Confirm Match") { changePlanLink { await onLinkPlan(linked.id) } }
            }
        }
        ForEach(context.candidates) { option in
            Button {
                changePlanLink { await onLinkPlan(option.id) }
            } label: {
                let extent = extentText(option.extent)
                LabeledContent(context.linkedPlan == nil ? "Link to \(option.title)" : "Switch to \(option.title)") {
                    Text(extent)
                        .accessibilityLabel(EstimateMarker.spoken(extent, isEstimated: option.isExtentEstimated))
                }
            }
        }
        if context.linkedPlan != nil, !isUnderCard {
            Button(role: .destructive) {
                changePlanLink { await onUnlinkPlan() }
            } label: {
                Label("Unlink from Planned Workout", systemImage: "link").font(.subheadline)
            }
        }
        if let planLinkFailureMessage {
            Text(planLinkFailureMessage).foregroundStyle(.red)
        }
    }

    private var currentSport: Sport { viewModel.activity.sport }
    private var currentVenue: Venue? { viewModel.activity.venue }
    /// The ⋯ menu (IOS-119): Edit, the plan link and Delete.
    private var moreMenu: some View {
        Menu("More", systemImage: "ellipsis") {
            Button("Edit…", systemImage: "pencil") { isEditing = true }
            if let context = viewModel.planLinkContext {
                if !context.candidates.isEmpty {
                    Menu(
                        context.linkedPlan == nil ? "Link to Planned Workout" : "Switch Planned Workout",
                        systemImage: "link"
                    ) {
                        ForEach(context.candidates) { option in
                            Button(option.title) { changePlanLink { await onLinkPlan(option.id) } }
                        }
                    }
                }
                if context.linkedPlan != nil {
                    Button("Unlink from Planned Workout", systemImage: "minus.circle") {
                        changePlanLink { await onUnlinkPlan() }
                    }
                }
            }
            // A course of its track, to run it again (IOS-164): only with a route to make it of.
            if let courses, routeMap != nil {
                Button("Save as Course", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath") {
                    Task { await courses.saveCourse(from: viewModel.activity, named: viewModel.title) }
                }
                .disabled(courses.isImporting)
            }
            Divider()
            Button("Delete Activity", systemImage: "trash", role: .destructive) {
                isShowingDeleteConfirmation = true
            }
        }
    }

    /// The planned workout card with its step bars and table (IOS-126), a function of its own for the reason `paceSections`
    /// is.
    @ViewBuilder
    private func plannedWorkoutSection(_ comparison: ActivityPlanComparison) -> some View {
        Section {
            // One row, so no list separator or row margins come between the card and its table.
            VStack(alignment: .leading, spacing: Self.planCardSpacing) {
                ActivityPlanCard(comparison: comparison) { isShowingPlan = true }
                // The planned steps against what was done, as the splits table is under its chart (IOS-141).
                if let measure = paceMeasure, viewModel.chartData.hasPace {
                    ActivityStepBars(
                        viewModel: viewModel, comparison: comparison, measure: measure, highlightedStep: highlightedStep,
                        spacing: Self.planCardSpacing)
                }
                if !comparison.steps.isEmpty {
                    ActivityIntervalsTable(
                        steps: comparison.steps, measure: paceMeasure,
                        // Without the bars there is nothing to highlight on.
                        shownStepIDs: paceMeasure != nil && viewModel.chartData.hasPace
                            ? Set(viewModel.chartData.steps.map(\.id)) : [],
                        highlighted: $highlightedStep)
                }
                // The same workout's earlier times, under the steps (IOS-134).
                if let progression { TemplateProgressSection(result: progression) }
            }
            if let planLinkContext = viewModel.planLinkContext {
                planLinkRows(planLinkContext, isUnderCard: true)
            }
        } header: {
            detailTitle("Planned Workout")
        }
    }

    /// Between the planned workout card, its step bars and their table.
    private static let planCardSpacing: CGFloat = 8

    /// How the pace card measures the sport shown (IOS-124); `nil` for a sport without a pace.
    private var paceMeasure: ActivityPaceMeasure? { ActivityPaceMeasure(sport: currentSport, system: .deviceDefault) }

    /// The average pace or speed as the details grid writes it, so the card and the grid agree.
    private var paceAverageText: String? {
        viewModel.figures(sport: currentSport).first { $0.kind == .pace || $0.kind == .speed }?.value
    }

    private func changePlanLink(_ action: @escaping () async -> Bool) {
        planLinkFailureMessage = nil
        Task {
            if await action() {
                dismiss()
            } else {
                planLinkFailureMessage = "The planned workout couldn't be changed."
            }
        }
    }

    private func extentText(_ extent: MicroCycleViewModel.PlannedCardSummary.Extent?) -> String {
        switch extent {
        case .duration(let seconds):
            Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        case .distance(let meters):
            viewModel.distanceText(meters)
        case nil:
            ""
        }
    }
}
