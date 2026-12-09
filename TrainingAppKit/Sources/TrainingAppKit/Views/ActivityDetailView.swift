import SwiftUI
import TrainingCore

/// The activity detail screen (design doc §2.2, IOS-118): the route on a map at the top (MVP4-109), or the sport's
/// header without a route; the name with the sport, place and date; the details grid; then the sections still to be
/// turned into cards (overlap, plan link, sport, charts, steps, zones, Delete).
struct ActivityDetailView: View {
    let viewModel: ActivityDetailViewModel
    /// Runs `MicroCycleViewModel.resolveOverlap(deleting:)` for the given activity id (MVP1-63) —
    /// `MicroCycleView` supplies this. `async` so the caller can await it before dismissing: whichever
    /// side of `viewModel.overlapContext` the athlete picks to delete, the sheet should only close
    /// once the delete has actually happened, not the instant the button is tapped.
    let onResolveOverlap: (UUID) async -> Void
    /// Runs `MicroCycleViewModel.deleteActivity(_:asOf:)` (MVP1-65) — the bottom-of-list "Delete
    /// Activity" button's action, gated behind `isShowingDeleteConfirmation`'s alert. `async` for
    /// the same reason as `onResolveOverlap`: the caller awaits it before dismissing, rather than
    /// firing a detached `Task` and dismissing immediately regardless of whether the delete has
    /// actually run yet. Independent of `onResolveOverlap`: always available, not just when
    /// `viewModel.overlapContext` flags an issue.
    let onDelete: () async -> Void
    /// Runs `MicroCycleViewModel.joinActivities(_:with:)` with the other piece of a
    /// ``OverlapRecommendation/join`` pair (MVP1-80). `async` for the same reason as
    /// `onResolveOverlap`: the screen closes only once the join has actually happened.
    /// Returns whether the join happened; the screen stays open (with a message) when it didn't.
    let onJoin: (Activity) async -> Bool
    /// Runs `MicroCycleViewModel.unjoinActivity(_:)` for this (joined) activity (MVP1-80); same
    /// success/stay-open contract as `onJoin`.
    let onUnjoin: () async -> Bool
    /// Loads the pieces this activity was joined from — empty for an ordinary activity — for the
    /// "Joined from" section (MVP1-80).
    let loadComponents: () async -> [Activity]
    /// Runs `MicroCycleViewModel.linkActivity(_:toPlan:)` for the given plan id (MVP2-42) — also used to
    /// confirm the current match. Same success/stay-open contract as `onJoin`.
    let onLinkPlan: (UUID) async -> Bool
    /// Runs `MicroCycleViewModel.unlinkActivity(_:)` (MVP2-42); same contract.
    let onUnlinkPlan: () async -> Bool
    /// Runs `MicroCycleViewModel.setActivitySport(_:sport:venue:)` (MVP2-151); returns whether it was saved.
    let onSetSport: (Sport, Venue?) async -> Bool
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
    /// Whether `.task` has looked for a route: until then there is no header and the title bar stays empty, so the
    /// name doesn't jump from one header into the other.
    @State private var hasLookedForRoute = false
    /// Whether the name over the header has scrolled away, so the title bar takes it over.
    @State private var isHeaderScrolledAway = false
    @Environment(\.activityRouteSource) private var routeSource
    /// Set when a join/unjoin was refused, so the sheet stays open and says so rather than
    /// closing as if it had worked.
    @State private var joinFailureMessage: String?
    /// Set when a link/unlink was refused, for the same reason as `joinFailureMessage`.
    @State private var planLinkFailureMessage: String?
    /// The recorded step highlighted on the charts after a tap on its card (MVP2-146).
    @State private var highlightedStepID: Int?
    /// The sport and venue the pickers show, seeded from the activity and kept after a save, since
    /// the view model doesn't change under the sheet.
    @State private var sport: Sport?
    @State private var venue: Venue?
    @State private var sportFailureMessage: String?
    /// Counts the changes made, so a save that finishes after a newer choice doesn't undo it.
    @State private var sportChangeCount = 0
    /// Whether the "Delete Activity?" confirmation alert (MVP1-65) is presented — a destructive,
    /// irreversible-from-the-UI action, so it's never triggered directly from the bottom button.
    @State private var isShowingDeleteConfirmation = false

    private static func timeFormat(timeZone: TimeZone) -> Date.FormatStyle {
        var format = Date.FormatStyle.dateTime.hour().minute()
        format.timeZone = timeZone
        return format
    }

    private var dateFormat: Date.FormatStyle {
        var format = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).hour().minute()
        format.timeZone = viewModel.timeZone
        return format
    }

    var body: some View {
        List {
            if let headerPicture {
                ActivityHeader(
                    name: viewModel.title, details: headerDetails, picture: headerPicture, top: headerTop,
                    nameHeight: $headerNameHeight
                ) {
                    isShowingRouteMap = true
                }
            }

            if let overlapContext = viewModel.overlapContext {
                Section("Overlap") {
                    OverlapSectionContent(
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
                            Task {
                                if await onJoin(overlapContext.otherActivity) {
                                    dismiss()
                                } else {
                                    joinFailureMessage = "These activities couldn't be joined."
                                }
                            }
                        }
                    )
                    if let joinFailureMessage {
                        Text(joinFailureMessage).foregroundStyle(.red)
                    }
                }
            }

            ActivityDetailsGrid(figures: viewModel.figures(), footnote: loadFootnote)

            if !components.isEmpty {
                Section {
                    ForEach(components) { piece in
                        LabeledContent(
                            piece.start.formatted(Self.timeFormat(timeZone: viewModel.timeZone)),
                            value: Duration.seconds(piece.duration).formatted(.time(pattern: .hourMinuteSecond))
                        )
                    }
                    Button("Unjoin Activities") {
                        Task {
                            if await onUnjoin() {
                                dismiss()
                            } else {
                                joinFailureMessage = "This activity couldn't be unjoined."
                            }
                        }
                    }
                    if let joinFailureMessage {
                        Text(joinFailureMessage).foregroundStyle(.red)
                    }
                } header: {
                    Text("Joined From")
                } footer: {
                    Text("This session was recorded in \(components.count) parts and is shown as one activity.")
                }
            }

            if let planLinkContext = viewModel.planLinkContext {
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

            sportSection

            // The heart rate and pace over time (MVP2-146), with a band for each recorded step, above
            // the step cards: a tap on a card highlights its span here.
            if viewModel.chartData.hasHeartRate {
                Section("Heart Rate Over Time") {
                    ActivityHeartRateChart(data: viewModel.chartData, highlightedStepID: highlightedStepID)
                    ActivityStepLegend(steps: viewModel.chartData.steps)
                }
            }
            if viewModel.chartData.hasPace {
                Section {
                    ActivityPaceChart(
                        data: viewModel.chartData, distanceSystem: .deviceDefault, highlightedStepID: highlightedStepID
                    )
                } header: {
                    Text(DistanceSystem.deviceDefault == .metric ? "Pace Over Time (min/km)" : "Pace Over Time (min/mi)")
                }
            }

            if let planLinkContext = viewModel.planLinkContext, !planLinkContext.linkedPlanSteps.isEmpty {
                WorkoutStepCardSection(
                    blocks: planLinkContext.linkedPlanSteps,
                    title: planLinkContext.linkedPlanStepsAreRecorded ? "Recorded Steps" : "Planned Steps",
                    // Only recorded steps have a span to highlight.
                    selection: planLinkContext.linkedPlanStepsAreRecorded ? $highlightedStepID : nil,
                    afterPlan: planLinkContext.linkedPlanAfter
                )
            }
            if viewModel.summary.timeInZone.total > 0 {
                Section {
                    // Every zone 1...5, not just the ones this activity actually reached (MVP1-70)
                    // -- unlike a zone breakdown of what happened, this is meant
                    // to read as the full five-zone scale the athlete can compare a session against,
                    // not just a summary of what happened. Iterates `HeartRateZone.allCases`, not a
                    // bare `1...5`, so `zone.color` below never needs a fallback for an
                    // out-of-range raw value -- there isn't one to guard against.
                    ForEach(HeartRateZone.allCases, id: \.self) { zone in
                        LabeledContent {
                            Text(viewModel.zoneText(zone: zone.rawValue))
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(zone.color)
                                    .frame(width: 8, height: 8)
                                    // Decorative only -- the zone number right next to it already
                                    // says what VoiceOver needs; without this it would add a
                                    // second, unlabeled stop to the swipe order for every row.
                                    .accessibilityHidden(true)
                                Text("Zone \(zone.rawValue)")
                            }
                        }
                    }
                } header: {
                    Text("Time in Zone")
                } footer: {
                    // The same zone breakdown above, collapsed into the two-bucket 80/20
                    // (polarized-training) model (MVP1-48) -- zone 0 (below zone 1) and zones 1-2
                    // are "Low", zones 3-5 are "Moderate-High", matching
                    // `TimeInZone.polarizedSplit`'s own zone grouping. A footer under the same
                    // section, not a second `Section`, since it's a rollup of the rows above it
                    // rather than new information.
                    Text(viewModel.polarizedText)
                }
            }

            // A centered red text button in its own section, not a toolbar icon (MVP1-65) --
            // matches the "Delete Account"-style destructive action at the bottom of a Settings
            // list, rather than a trash icon sitting next to everyday navigation controls.
            Section {
                Button("Delete Activity", role: .destructive) {
                    isShowingDeleteConfirmation = true
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        // The planned step cards' spacer rows are one point high (``WorkoutStepListSpacerRow``).
        .environment(\.defaultMinListRowHeight, 1)
        .navigationTitle(isTitleInBar ? viewModel.title : "")
        .modifier(ActivityHeaderBackdrop(
            picture: headerPicture, nameHeight: headerNameHeight, top: $headerTop, isScrolledAway: $isHeaderScrolledAway
        ))
        .navigationDestination(isPresented: $isShowingRouteMap) {
            if let routeMap {
                ActivityRouteMapScreen(line: routeMap.route, library: routeMap.library, supply: routeMap.supply)
            }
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
        // Irreversible from the UI (MVP1-65) -- always confirmed, never triggered directly from
        // the bottom button.
        .alert("Delete Activity?", isPresented: $isShowingDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                Task {
                    await onDelete()
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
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

    /// The lines under the name: the sport and the place, once found, and the date. The sport's name is left out where
    /// it is the name already (an activity without a plan), keeping only its venue.
    private var headerDetails: [String] {
        let sport = viewModel.title == currentSport.displayName
            ? currentVenue?.displayName : currentSport.displayName(venue: currentVenue)
        let line = [sport, placeName].compactMap(\.self).joined(separator: " · ")
        return (line.isEmpty ? [] : [line]) + [viewModel.activity.start.formatted(dateFormat)]
    }

    /// Where an estimated load comes from, or why there is none, under the details grid (MVP2-8).
    private var loadFootnote: String? {
        if viewModel.summary.load.confidence <= 0 { return "Load could not be computed for this activity." }
        if viewModel.isLoadFromPerceivedEffort { return "Load estimated from perceived effort rather than heart rate." }
        if viewModel.isLoadEstimated { return "Load is an estimate." }
        return nil
    }

    /// The "Planned Workout" section (MVP2-42): which plan this activity completed, with the means to
    /// confirm, change or undo that. Every action dismisses on success, since the screen's view
    /// model is a snapshot of the activity as it was when the screen opened.
    @ViewBuilder
    private func planLinkSection(_ context: PlanLinkContext) -> some View {
        Section {
            if let linked = context.linkedPlan {
                LabeledContent("Completes", value: linked.title)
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
            if context.linkedPlan != nil {
                Button("Unlink from Planned Workout", role: .destructive) {
                    changePlanLink { await onUnlinkPlan() }
                }
            }
            if let planLinkFailureMessage {
                Text(planLinkFailureMessage).foregroundStyle(.red)
            }
        } header: {
            Text("Planned Workout")
        } footer: {
            if context.linkedPlan == nil {
                Text("This activity isn't linked to a planned workout. Only plans on the same day can be linked.")
            }
        }
    }

    private var currentSport: Sport { sport ?? viewModel.activity.sport }
    private var currentVenue: Venue? { sport == nil ? viewModel.activity.venue : venue }

    /// The sport and venue the athlete can correct (MVP2-151), e.g. a treadmill run the Watch
    /// recorded as outdoors. A linked activity starts with its plan's (TrainingKit).
    private var sportSection: some View {
        Section {
            Picker("Sport", selection: Binding(get: { currentSport }, set: { setSport($0, venue: currentVenue) })) {
                ForEach(sportOptions, id: \.self) { sport in
                    Text(sport.displayName).tag(sport)
                }
            }
            if !Venue.choices(for: currentSport).isEmpty {
                Picker("Venue", selection: Binding(get: { currentVenue }, set: { setSport(currentSport, venue: $0) })) {
                    Text("Not Set").tag(nil as Venue?)
                    ForEach(venueOptions, id: \.self) { venue in
                        Text(venue.displayName).tag(venue as Venue?)
                    }
                }
            }
            if let sportFailureMessage {
                Text(sportFailureMessage).foregroundStyle(.red)
            }
        } header: {
            Text("Sport")
        }
    }

    /// The selectable sports, plus the activity's own when it's another (e.g. imported from Health).
    private var sportOptions: [Sport] {
        Sport.selectable.contains(currentSport) ? Sport.selectable : Sport.selectable + [currentSport]
    }

    /// The venues for the sport, plus the activity's own when it's not one of them, e.g. a plain
    /// "outdoors" HealthKit recorded.
    private var venueOptions: [Venue] {
        let choices = Venue.choices(for: currentSport)
        guard let venue = currentVenue, !choices.contains(venue) else { return choices }
        return [venue] + choices
    }

    private func setSport(_ newSport: Sport, venue newVenue: Venue?) {
        // A venue the new sport doesn't have is dropped, but the activity's own is kept while its sport
        // is unchanged (e.g. a plain "outdoors" from Health).
        let keepsOwnVenue = newSport == currentSport && newVenue == currentVenue
        let allowed = newVenue.flatMap { keepsOwnVenue || Venue.choices(for: newSport).contains($0) ? $0 : nil }
        sportFailureMessage = nil
        // Shown at once, so the pickers don't sit on the old value until the save is done (and the
        // list under them reflows); put back if the save fails.
        let previous = (sport, venue)
        sport = newSport
        venue = allowed
        sportChangeCount += 1
        let change = sportChangeCount
        Task {
            if await !onSetSport(newSport, allowed), change == sportChangeCount {
                (sport, venue) = previous
                sportFailureMessage = "The sport couldn't be changed."
            }
        }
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

/// The "Overlap" section's content in `ActivityDetailView` (MVP1-63) — a plain-language
/// description of the issue plus resolution buttons, both driven by `context.recommendation`.
/// Split out from `ActivityDetailView.body` since a `switch` over all five recommendation types
/// reads more clearly as its own small view than inline in that `List`.
private struct OverlapSectionContent: View {
    /// The activity whose own detail screen this section is inside — as distinct from
    /// `context.otherActivity`, the other side of the pair.
    let thisActivity: Activity
    let context: OverlapContext
    let timeZone: TimeZone
    /// Called with the id of whichever activity (`thisActivity` or `context.otherActivity`) the
    /// athlete picked to delete.
    let onResolve: (UUID) -> Void
    /// Called when the athlete accepts a ``OverlapRecommendation/join`` — combines `thisActivity`
    /// with `context.otherActivity` into one.
    let onJoin: () -> Void

    private static func timeFormat(timeZone: TimeZone) -> Date.FormatStyle {
        var format = Date.FormatStyle.dateTime.hour().minute()
        format.timeZone = timeZone
        return format
    }

    /// "Cycling at 14:32" — names the other side of the pair for the section's description text.
    private var otherActivityDescription: Text {
        let time = Text(context.otherActivity.start, format: Self.timeFormat(timeZone: timeZone))
        return Text("\(context.otherActivityTitle) at \(time)")
    }

    var body: some View {
        switch context.recommendation {
        case .duplicate(_, let remove):
            Text("This looks like a duplicate of \(otherActivityDescription).")
                .foregroundStyle(.secondary)
            // `remove` already names the correct side regardless of whether `thisActivity` is the
            // one to keep or the one to remove — a single, pre-decided action, unlike
            // `.merge`/`.conflict` below, which need the athlete to pick.
            Button("Remove Duplicate", role: .destructive) {
                onResolve(remove)
            }
        case .merge:
            Text("This overlaps \(otherActivityDescription), but the data differs — pick which one to keep.")
                .foregroundStyle(.secondary)
            resolutionButtons
        case .conflict:
            Text(
                "This overlaps \(otherActivityDescription) — they likely describe the same session. Pick which one actually happened."
            )
            .foregroundStyle(.secondary)
            resolutionButtons
        case .join:
            Text(
                "This and \(otherActivityDescription) look like one session that was recorded in two parts."
            )
            .foregroundStyle(.secondary)
            Button("Join into One Activity", action: onJoin)
        case .possibleMultisport:
            Text(
                "This is close to \(otherActivityDescription) — likely a separate leg of the same multisport session. No action needed."
            )
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var resolutionButtons: some View {
        Button("Keep This, Delete Other") {
            onResolve(context.otherActivity.id)
        }
        Button("Keep Other, Delete This", role: .destructive) {
            onResolve(thisActivity.id)
        }
    }
}
