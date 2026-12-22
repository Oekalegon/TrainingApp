#if os(macOS)
import GeoCore
import SwiftUI
import Tracks
import TrainingCore

/// The info panel on the workout selected in the calendar (MAC-104, MAC-112): the iPhone's activity and Planned Workout
/// views, one tab per section. The map and the elevation profile stay above the tabs, which scroll under them; only the
/// summary tab has the summary. A plan not yet done is changed on its summary tab, each change saved as it is made.
struct WorkoutInspectorView: View {
    let viewModel: MonthCalendarViewModel
    let entry: MonthCalendarViewModel.Entry
    @State private var details: MonthCalendarViewModel.EntryDetails?
    @State private var hasRead = false
    /// The template's earlier runs for the Steps tab (IOS-134, APP-76).
    @State private var progression: TemplateProgressResult?
    @Environment(\.activityRouteSource) private var routeSource
    /// The map of a completed workout's route (MVP4-107, part b); `nil` without a route.
    @State private var routeMap: RouteMapViewModel?
    @State private var isShowingRouteMap = false
    /// The course of a plan not yet done (IOS-159): its own, else its race day's; `nil` without one.
    @State private var course: CourseViewModel?
    @State private var courseDestination: CourseCardDestination?
    /// The tab last chosen, kept from one workout to the next; the summary where the workout has no such tab.
    @AppStorage("workoutInfoTab") private var chosenTab = WorkoutInfoTab.summary
    /// The stretch picked in a tab, marked on the map and the profile too.
    @State private var highlight = WorkoutPanelHighlight()
    /// Where the completed workout was when, to put a picked stretch on its map.
    @State private var positions: ActivityRoutePositions?
    /// The picked stretch on the map, worked out when the pick changes rather than as the pointer moves.
    @State private var stretch: [Coordinate] = []
    @Environment(\.activityMapTypes) private var activityMapTypes
    /// The panel's height, which its map and charts are sized to.
    @State private var panelHeight: CGFloat = 900

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                pinnedTop
                WorkoutInfoTabBar(tabs: tabs, selection: tabSelection, title: tabTitle) { moreMenu }
            }
            // One colour behind the map's fade, the profile and the tab bar, so the map ends without an edge.
            .background(WorkoutPanelMap<EmptyView>.background)
            .environment(\.activityChartMaxHeight, MacLayout.chartMaxHeight(inspector: panelHeight))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
            Divider()
            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                // The tab bar names the tab: the iPhone screens' titles would become the window's.
                .environment(\.isInWorkoutInfoPanel, true)
                .environment(\.workoutPanelHighlight, highlight)
        }
        // Read again after a reload or a change: the iPhone's can arrive while the workout is shown.
        .task(id: ReadKey(entry: entry, revision: viewModel.revision)) {
            await viewModel.openEditor(for: entry)
            details = await viewModel.details(of: entry)
            hasRead = true
        }
        // Keyed on the workout alone: a reload of the same one keeps its map, and a read the reload cancels can't
        // leave it without one.
        .task(id: completedActivityID) {
            routeMap = nil
            positions = nil
            guard let id = completedActivityID, let routeSource else { return }
            let parts = (try? await viewModel.model.components(ofJoinedActivity: id))?.map(\.id) ?? []
            let map = await routeSource.map(activityID: id, parts: parts)
            guard !Task.isCancelled else { return }
            routeMap = map
            positions = map.map { ActivityRoutePositions(route: $0.route) }
        }
        // The template's earlier runs for the Steps tab (IOS-134); read again after a reload or a new plan link, and a read
        // a newer one cancels never writes its result.
        // Keyed on the activity read, not the entry: the entry changes before `details` holds the new workout, and a
        // task started then would find no activity and never run again.
        .task(id: ProgressionKey(activityID: completedActivityID, revision: viewModel.revision)) {
            progression = nil
            guard let activity = completedActivity else { return }
            let result = await TemplateProgressLoader.load(forActivity: activity, model: viewModel.model)
            if !Task.isCancelled { progression = result }
        }
        // Read again when the plan's course changes, or after a reload (a rename on the Courses side).
        .task(id: CourseKey(courseID: planCourseID, revision: viewModel.revision)) {
            course = await CourseViewModel.loaded(
                course, courseID: planCourseID, model: viewModel.model,
                makeMap: ActivityRouteSource.courseMapMaker(routeSource))
        }
        .onChange(of: StretchKey(span: highlight.span, hasPositions: positions != nil, course: shownCourse?.map.map(ObjectIdentifier.init)), initial: true) {
            stretch = currentStretch()
        }
        .courseCardDestinations($courseDestination, viewModel: shownCourse)
        .sheet(isPresented: $isShowingRouteMap) {
            if let routeMap {
                MacRouteMapSheet(title: entry.title, map: routeMap)
            }
        }
    }

    /// What the picked stretch on the map depends on.
    private struct StretchKey: Equatable {
        let span: ClosedRange<Double>?
        let hasPositions: Bool
        let course: ObjectIdentifier?
    }

    private struct ReadKey: Equatable {
        let entry: MonthCalendarViewModel.Entry
        let revision: Int
    }

    private struct CourseKey: Equatable {
        let courseID: UUID?
        let revision: Int
    }

    /// The course of the plan shown, when it is not yet done; none for a completed workout, which has its route.
    private var planCourseID: UUID? {
        guard entry.status != .completed, let planID = entry.planID else { return nil }
        return viewModel.courseID(ofPlanID: planID)
    }

    /// The course shown: the one read for the plan's course now, not one left from before a change.
    private var shownCourse: CourseViewModel? {
        guard let course, course.courseID == planCourseID else { return nil }
        return course
    }

    /// The completed workout shown, whose Matched Workouts are read; `nil` for a plan or before the details are read.
    private var completedActivity: Activity? {
        guard case .completed(let completed) = details?.content else { return nil }
        return completed.activity.activity
    }

    /// The completed workout shown, whose route is put on a map. Reading the route puts the blocks its map lacks
    /// first in line to be built.
    private var completedActivityID: UUID? {
        guard case .completed(let completed) = details?.content else { return nil }
        return completed.activity.activity.id
    }

    // MARK: - Tabs

    /// The tabs with something to show, in the order of the iPhone's cards.
    private var tabs: [WorkoutInfoTab] {
        switch details?.content {
        case .completed(let completed):
            let activity = completed.activity
            var tabs: [WorkoutInfoTab] = [.summary]
            if activity.heartRate != nil { tabs.append(.heartRate) }
            if let measure = paceMeasure(activity), activity.chartData.hasPace {
                tabs.append(.pace)
                if !activity.paceSplits(measure: measure).isEmpty { tabs.append(.splits) }
            }
            if activity.power != nil { tabs.append(.power) }
            if activity.elevation != nil { tabs.append(.elevation) }
            if activity.planComparison != nil || !completed.steps.isEmpty { tabs.append(.steps) }
            if !activity.runningMetrics.isEmpty { tabs.append(.dynamics) }
            return tabs
        case .planned(let planned):
            var tabs: [WorkoutInfoTab] = [.summary]
            if planned.detail.stepTable() != nil { tabs.append(.steps) }
            if shownCourse?.elevation != nil { tabs.append(.elevation) }
            if planned.detail.expectedZoneRows != nil { tabs.append(.zones) }
            return tabs
        case nil:
            return [.summary]
        }
    }

    /// The tab shown: the one chosen, or the summary when this workout hasn't got it.
    private var shownTab: WorkoutInfoTab {
        tabs.contains(chosenTab) ? chosenTab : .summary
    }

    private var tabSelection: Binding<WorkoutInfoTab> {
        Binding(get: { shownTab }, set: { chosenTab = $0 })
    }

    private func tabTitle(_ tab: WorkoutInfoTab) -> String {
        guard case .completed(let completed) = details?.content else { return tab.title() }
        let activity = completed.activity
        return tab.title(
            isSpeed: paceMeasure(activity)?.style == .speed,
            isCadenceOnly: activity.runningMetrics.allSatisfy { $0.kind == .pedalCadence })
    }

    private func paceMeasure(_ activity: ActivityDetailViewModel) -> ActivityPaceMeasure? {
        ActivityPaceMeasure(sport: activity.activity.sport, system: .deviceDefault)
    }

    // MARK: - Above the tabs

    /// The map and the elevation profile, on every tab, with what is picked in the tab marked on both. A click on the map
    /// opens it larger; one on the profile shows the Elevation tab.
    @ViewBuilder
    private var pinnedTop: some View {
        switch details?.content {
        case .completed(let completed):
            let activity = completed.activity
            let profile = activity.elevation.map { elevation in
                profileButton {
                    ActivityElevationChart(
                        viewModel: activity, elevation: elevation, span: highlight.span, height: profileHeight)
                    .panelHoverLine(highlight)
                }
            }
            if let routeMap {
                WorkoutPanelMap(
                    map: routeMap, highlight: stretch, hover: highlight,
                    marker: { [positions] hovered in
                        positions?.coordinate(at: activity.activity.start.addingTimeInterval(hovered))
                    },
                    hasProfile: profile != nil,
                    height: MacLayout.mapHeight(inspector: panelHeight, hasProfile: profile != nil),
                    profileRoom: profileHeight + 30,
                    onOpen: { isShowingRouteMap = true }
                ) { profile }
                // The look the athlete chose for this workout on the iPhone, which came with it (IOS-149).
                .environment(\.mapIsNight, activity.startedAtNight)
                .environment(\.activityMapType, activityMapTypes.type(for: activity.activity.id, saved: activity.activity.mapType))
            } else {
                profile
            }
        case .planned:
            let profile = shownCourse?.elevation.map { elevation in
                profileButton {
                    CourseElevationChart(
                        elevation: elevation, span: highlight.span, height: profileHeight)
                    .panelHoverLine(highlight)
                }
            }
            if let map = shownCourse?.map {
                WorkoutPanelMap(
                    map: map, highlight: stretch, hover: highlight,
                    marker: { [length = courseLength(map.route)] in
                        CourseRouteLine.coordinate(atDistance: $0, ofCourseLength: length, on: map.route)
                    },
                    hasProfile: profile != nil,
                    height: MacLayout.mapHeight(inspector: panelHeight, hasProfile: profile != nil),
                    profileRoom: profileHeight + 30,
                    onOpen: { courseDestination = .map }
                ) { profile }
                // Not of an activity: automatic by the clock, as the iPhone's Planned Workout view.
                .environment(\.mapIsNight, MapType.isNight(at: .now))
            } else {
                profile
            }
        case nil:
            EmptyView()
        }
    }

    private var profileHeight: CGFloat {
        min(120, max(70, MacLayout.mapHeight(inspector: panelHeight, hasProfile: true) * 0.24))
    }

    /// The course's length as its profile measures it, which the map's line measures a little differently.
    private func courseLength(_ route: Route) -> Double {
        shownCourse?.elevation?.distanceMeters ?? route.length
    }

    /// The picked stretch on the route of a done workout or a plan's course; empty when nothing is picked.
    private func currentStretch() -> [Coordinate] {
        guard let span = highlight.span else { return [] }
        switch details?.content {
        case .completed(let completed):
            let start = completed.activity.activity.start
            return positions?.coordinates(
                from: start.addingTimeInterval(span.lowerBound), to: start.addingTimeInterval(span.upperBound)) ?? []
        case .planned:
            guard let route = shownCourse?.map?.route else { return [] }
            return CourseRouteLine.coordinates(
                fromDistance: span.lowerBound, to: span.upperBound, ofCourseLength: courseLength(route), on: route)
        case nil:
            return []
        }
    }

    private func profileButton(@ViewBuilder chart: () -> some View) -> some View {
        Button {
            chosenTab = .elevation
        } label: {
            chart()
                .padding(.horizontal)
                .padding(.top, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show the elevation")
        .accessibilityHint("Shows the Elevation tab.")
    }

    /// The ⋯ menu at the end of the tab bar, as the iPhone's (IOS-119, IOS-166): Save as Course for a done workout with a
    /// route, Delete for a plan that can still be changed. Nothing when it would be empty.
    @ViewBuilder
    private var moreMenu: some View {
        let courseActivityID = routeMap == nil ? nil : completedActivityID
        let deletablePlanID = viewModel.canEdit(entry) ? entry.planID : nil
        if courseActivityID != nil || deletablePlanID != nil {
            Menu {
                if let courseActivityID {
                    // To run it again (IOS-164): the course is then selected and shown.
                    Button("Save as Course", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath") {
                        Task { await viewModel.saveCourse(fromActivityID: courseActivityID, named: entry.title) }
                    }
                    .disabled(viewModel.courses.isImporting)
                }
                if let deletablePlanID {
                    // As the Delete key: Undo takes it back.
                    Button("Delete Planned Workout", systemImage: "trash", role: .destructive) {
                        Task { await viewModel.delete(planID: deletablePlanID) }
                    }
                }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .labelStyle(.iconOnly)
            .imageScale(.large)
            .fixedSize()
            .help("More")
        }
    }

    // MARK: - The tabs' contents

    @ViewBuilder
    private var tabContent: some View {
        switch details?.content {
        case .completed(let completed):
            completedTab(completed)
        case .planned(let planned):
            plannedTab(planned)
        case nil:
            if hasRead {
                ContentUnavailableView(
                    "Workout Not Found", systemImage: "questionmark.circle",
                    description: Text("This workout couldn't be read. It may no longer be there."))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func completedTab(_ completed: MonthCalendarViewModel.EntryDetails.Completed) -> some View {
        let activity = completed.activity
        let measure = paceMeasure(activity)
        switch shownTab {
        case .summary:
            CompletedSummaryForm(
                entry: entry, completed: completed, date: dateText(withTime: true), progression: progression, showSteps: { chosenTab = .steps })
        case .heartRate:
            ActivityHeartRateDetailScreen(viewModel: activity)
        case .pace:
            if let measure {
                ActivityPaceDetailScreen(
                    viewModel: activity, measure: measure,
                    averageText: activity.figures(sport: activity.activity.sport)
                        .first { $0.kind == .pace || $0.kind == .speed }?.value,
                    system: .deviceDefault, showsSplits: false, showsBestEfforts: true)
            }
        case .splits:
            if let measure {
                List {
                    Section {
                        ActivitySplitsCard(viewModel: activity, measure: measure) { chosenTab = .pace }
                    }
                }
            }
        case .elevation:
            if let elevation = activity.elevation {
                // The map is above the tabs already.
                ActivityElevationDetailScreen(viewModel: activity, elevation: elevation, routeMap: nil, measure: measure)
            }
        case .steps:
            if let comparison = activity.planComparison {
                ActivityPlanDetailScreen(viewModel: activity, comparison: comparison, measure: measure)
            } else {
                ScrollView {
                    WorkoutStepCardList(blocks: completed.steps, afterPlan: completed.after)
                        .padding()
                }
            }
        case .dynamics:
            ActivityRunningDynamicsDetailScreen(viewModel: activity, metrics: activity.runningMetrics)
        case .power:
            ActivityPowerDetailScreen(viewModel: activity)
        case .zones:
            EmptyView()
        }
    }

    @ViewBuilder
    private func plannedTab(_ planned: MonthCalendarViewModel.EntryDetails.Planned) -> some View {
        switch shownTab {
        case .summary:
            PlannedSummaryForm(
                viewModel: viewModel, entry: entry, planned: planned, edit: viewModel.edit(for: entry),
                course: shownCourse)
        case .steps:
            PlannedStepsDetailScreen(viewModel: planned.detail)
        case .elevation:
            if let elevation = shownCourse?.elevation {
                // The map is above the tabs already.
                CourseElevationDetailScreen(elevation: elevation, routeMap: nil)
            }
        case .zones:
            if let zones = planned.detail.expectedZoneRows {
                List {
                    Section {
                        PlannedZonesCard(zones: zones)
                    } footer: {
                        Text(zones.basis).wrapsInListFooter(lines: 6)
                    }
                }
            }
        case .heartRate, .pace, .splits, .power, .dynamics:
            EmptyView()
        }
    }

    private func dateText(withTime: Bool) -> String {
        guard let details else { return "" }
        let calendar = viewModel.calendar
        let day = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.wide).year()
        return details.date.formatted(withTime ? day.hour().minute() : day)
    }
}

/// The name of the workout at the top of the summary tab, as the iPhone's header has it (IOS-118, IOS-166) without the
/// picture, which is above the tabs: the sport in the intensity's colour, the date, the calendar's note and the tags.
private struct WorkoutInfoTitle: View {
    let name: String
    let sport: String?
    let sportTint: Color?
    let date: String
    let note: String?
    let tags: [ActivityTag]
    var weather: ActivityWeatherLine?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .appFont(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if let sport {
                Text(sport)
                    .appFont(.title3)
                    .foregroundStyle(sportTint ?? .secondary)
            }
            Text(date)
                .foregroundStyle(.secondary)
            if let note {
                Text(note).appFont(.callout.weight(.semibold))
            }
            if !tags.isEmpty {
                TagFlowLayout {
                    ForEach(tags, id: \.self) { tag in
                        Text(tag.displayName)
                            .appFont(.footnote.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                    }
                }
                .padding(.top, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Tags")
                .accessibilityValue(tags.map(\.displayName).formatted(.list(type: .and)))
            }
            if let weather {
                ActivityWeatherView(weather: weather).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The summary tab of a completed workout: the name, the details grid, the notes and the plan it completes. It is
/// view-only, as completed workouts are on the Mac (MAC-103).
private struct CompletedSummaryForm: View {
    let entry: MonthCalendarViewModel.Entry
    let completed: MonthCalendarViewModel.EntryDetails.Completed
    let date: String
    /// The template's earlier runs, shown under the planned workout card; `nil` for none.
    let progression: TemplateProgressResult?
    /// Shows the Steps tab, which the plan card opens as on the iPhone.
    var showSteps: () -> Void = {}

    var body: some View {
        let activity = completed.activity
        let sport = activity.activity.sport
        let venue = activity.activity.venue
        Form {
            Section {
                WorkoutInfoTitle(
                    name: activity.title, sport: activity.headerSport(sport, venue: venue),
                    sportTint: activity.intensity?.tint, date: date, note: entry.status.note, tags: activity.tags,
                    weather: activity.weatherLine(sport: sport, venue: venue))
            }
            // The iPhone's overlap card, to read: it is resolved there (APP-78).
            if let overlap = completed.overlap {
                Section("Overlap") {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            overlap.message(timeZone: activity.timeZone)
                            if overlap.recommendation != .possibleMultisport {
                                Text("Resolve it on your iPhone.").appFont(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.yellow).accessibilityHidden(true)
                    }
                }
            }
            ActivityDetailsGrid(
                figures: activity.figures(sport: sport), footnote: activity.loadFootnote, shoeName: activity.shoeName)
            if let notes = activity.activity.notes {
                Section("Notes") { Text(notes) }
            }
            // The iPhone's planned workout card: the plan's figures against what was done, and how much was completed.
            if let comparison = activity.planComparison {
                Section("Planned Workout") {
                    ActivityPlannedWorkoutBlock(
                        viewModel: activity, comparison: comparison,
                        measure: ActivityPaceMeasure(sport: sport, system: .deviceDefault), progression: progression,
                        onSelect: showSteps)
                }
            } else if let name = completed.plannedName {
                Section("Planned Workout") { LabeledContent("Completes", value: name) }
            } else if let suggested = completed.suggestedPlanName {
                Section("Planned Workout") {
                    LabeledContent("Was this your planned workout?", value: suggested)
                    Text("Link it on your iPhone.").appFont(.caption).foregroundStyle(.secondary)
                }
            }
            if !completed.parts.isEmpty {
                Section {
                    ActivityJoinedCard(
                        components: completed.parts, timeZone: activity.timeZone,
                        footnote: "You can undo this on your iPhone.")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// The summary tab of a plan: its name, the expected figures, and for a plan not yet done the fields of the iPhone's
/// sheet, saved as they are changed (MAC-104). A plan done and not yet uploaded is shown, not changed.
private struct PlannedSummaryForm: View {
    let viewModel: MonthCalendarViewModel
    let entry: MonthCalendarViewModel.Entry
    let planned: MonthCalendarViewModel.EntryDetails.Planned
    let edit: MonthCalendarViewModel.PlanEdit?
    let course: CourseViewModel?

    var body: some View {
        let detail = planned.detail
        let summary = detail.summary
        Form {
            Section {
                WorkoutInfoTitle(
                    name: summary.name ?? entry.title, sport: detail.headerSport(summary),
                    sportTint: detail.intensity?.tint, date: detail.dayText, note: entry.status.note,
                    tags: detail.tags)
            }
            ActivityDetailsGrid(
                figures: detail.figures(summary: summary, ascentMeters: course?.elevation?.stats.gainMeters),
                footnote: detail.footnote(summary), title: "Expected")
            if entry.status == .doneNotUploaded {
                Section {
                    Text("The figures are the plan's. The workout's own arrive with an upload from the iPhone.")
                        .foregroundStyle(.secondary)
                }
            }
            if planned.isWorkoutMissing {
                Section { Text("This plan's workout is no longer in the library.").foregroundStyle(.secondary) }
            }
            if let edit {
                PlannedWorkoutFormFields(viewModel: edit.editor)
                    .environment(\.planFieldsCommit, save)
            }
            if let course {
                courseNote(course)
            }
        }
        .formStyle(.grouped)
        // The date picker shows the athlete's days, as the calendar does.
        .environment(\.timeZone, viewModel.calendar.timeZone)
        // On the form, not the fields: a modifier on a group of sections is applied to every row.
        // The fields without an end to their editing.
        .onChange(of: edit?.editor.date) { save() }
        .onChange(of: edit?.editor.venue) { save() }
        .onChange(of: edit?.editor.loadOverride) { save() }
        // A name still being typed when another workout is clicked, or another tab.
        .onDisappear { save() }
        // A new form for a new editor: nothing of the old one's stays.
        .id(edit.map(ObjectIdentifier.init))
    }

    private func save() {
        guard let edit else { return }
        Task { await viewModel.save(edit) }
    }

    /// Why the course's map and profile aren't above the tabs, when they aren't.
    @ViewBuilder
    private func courseNote(_ course: CourseViewModel) -> some View {
        switch course.state {
        case .missing:
            Section("Course") { Text("This course isn’t on this Mac.").foregroundStyle(.secondary) }
        case .failed(let text):
            Section("Course") { Text(text).foregroundStyle(.secondary) }
        case .loaded:
            if course.elevation == nil, let text = course.noElevationText {
                Section("Course") { Text(text).foregroundStyle(.secondary) }
            } else if course.course?.source == .drawn, course.elevation != nil {
                // A drawn course's heights are the elevation model's (IOS-163), whose licence asks for the credit.
                Section {
                    Text(CourseHeightsCredit.text).appFont(.footnote).foregroundStyle(.secondary)
                }
            }
        case .loading:
            EmptyView()
        }
    }
}

/// The map at the top of the info panel, as the iPhone's header draws it (IOS-118, IOS-149): in the workout's chosen or
/// automatic look, without labels, fading into the background at the bottom, with the short credit that leaves. The
/// elevation profile is drawn over the bottom of the map, where the fade has nearly covered it. Still, so a drag doesn't
/// move it; a click opens it larger.
private struct WorkoutPanelMap<Profile: View>: View {
    let map: RouteMapViewModel
    /// The stretch picked in a tab (MAC-112).
    let highlight: [Coordinate]
    /// The panel's pick, for the moment the pointer is on. Read here rather than by the inspector, so a move of the
    /// pointer draws the map again and not the whole panel.
    let hover: WorkoutPanelHighlight
    /// Where the route is at a moment the pointer is on in a tab's chart (MAC-112).
    let marker: (Double) -> Coordinate?
    /// Whether a profile is drawn over the map's bottom, which makes the map and its fade taller.
    let hasProfile: Bool
    let height: Double
    /// The room the profile takes over the map's bottom, with its axis.
    let profileRoom: Double
    let onOpen: () -> Void
    @ViewBuilder let profile: () -> Profile

    /// How high the fade into the background is: over the profile it is nearly opaque.
    private var fadeHeight: Double { height * (hasProfile ? 0.8 : 0.45) }
    /// Where the route stays above.
    private var routeInset: Double { hasProfile ? profileRoom + 16 : 66 }

    var body: some View {
        ZStack(alignment: .bottom) {
            Button(action: onOpen) {
                RouteMapView(
                    viewModel: map, topInset: 8, bottomInset: routeInset, showsCredit: false,
                    sketchesWithoutMap: true, marker: hover.hovered.flatMap(marker), highlight: highlight, zoomsToHighlight: true,
                    showsLabels: false)
                    .allowsHitTesting(false)
                    .frame(height: height)
                    .overlay(alignment: .bottom) {
                        LinearGradient(stops: fadeStops, startPoint: .top, endPoint: .bottom)
                            .frame(height: fadeHeight)
                            .allowsHitTesting(false)
                    }
                    .clipped()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Map of the route")
            .accessibilityHint("Opens the map larger.")
            profile()
        }
        .overlay(alignment: .topTrailing) {
            if case .ready = map.state {
                MapCredit().padding(8)
            }
        }
    }

    /// The iPhone header's fade, or with a profile a long, gradual one that is nearly opaque by the profile's top
    /// (about 0.63 down), so the profile's lines read over it and the map still shows faintly through.
    private var fadeStops: [Gradient.Stop] {
        let stops: [(opacity: Double, location: Double)] = hasProfile
            ? [(0, 0), (0.08, 0.12), (0.22, 0.25), (0.42, 0.4), (0.65, 0.52), (0.88, 0.63), (0.95, 0.8), (1, 1)]
            : ActivityHeaderBackdrop.fade.map { ($0.opacity, $0.location) }
        return stops.map { .init(color: WorkoutPanelMap<EmptyView>.background.opacity($0.opacity), location: $0.location) }
    }
}

extension WorkoutPanelMap where Profile == EmptyView {
    /// The colour of the top of the panel, which the map fades into.
    static var background: Color { Color(nsColor: .windowBackgroundColor) }
}

/// A workout's route on a map to pan and zoom, opened from the inspector.
private struct MacRouteMapSheet: View {
    let title: String
    let map: RouteMapViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ActivityRouteMapScreen(line: map.route, library: map.library, supply: map.supply, title: title)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .frame(minWidth: 640, idealWidth: 900, minHeight: 480, idealHeight: 700)
    }
}

/// What the Matched Workouts read depends on: the done workout shown, and the store's revision.
private struct ProgressionKey: Equatable {
    let activityID: UUID?
    let revision: Int
}
#endif
