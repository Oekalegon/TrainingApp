#if os(macOS)
import SwiftUI
import TrainingCore

/// The info panel on the workout selected in the calendar (MAC-104, MAC-112): the iPhone's activity and Planned Workout
/// views, one tab per section. The map and the elevation profile stay above the tabs, which scroll under them; only the
/// summary tab has the summary. A plan not yet done is changed on its summary tab, each change saved as it is made.
struct WorkoutInspectorView: View {
    let viewModel: MonthCalendarViewModel
    let entry: MonthCalendarViewModel.Entry
    @State private var details: MonthCalendarViewModel.EntryDetails?
    @State private var hasRead = false
    @Environment(\.activityRouteSource) private var routeSource
    /// The map of a completed workout's route (MVP4-107, part b); `nil` without a route.
    @State private var routeMap: RouteMapViewModel?
    @State private var isShowingRouteMap = false
    /// The course of a plan not yet done (IOS-159): its own, else its race day's; `nil` without one.
    @State private var course: CourseViewModel?
    @State private var courseDestination: CourseCardDestination?
    /// The tab last chosen, kept from one workout to the next; the summary where the workout has no such tab.
    @AppStorage("workoutInfoTab") private var chosenTab = WorkoutInfoTab.summary

    var body: some View {
        VStack(spacing: 0) {
            pinnedTop
            if tabs.count > 1 {
                WorkoutInfoTabBar(tabs: tabs, selection: tabSelection, title: tabTitle)
            }
            Divider()
            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                // The tab bar names the tab: the iPhone screens' titles would become the window's.
                .environment(\.isInWorkoutInfoPanel, true)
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
            guard let id = completedActivityID, let routeSource else { return }
            let parts = (try? await viewModel.model.components(ofJoinedActivity: id))?.map(\.id) ?? []
            let map = await routeSource.map(activityID: id, parts: parts)
            if !Task.isCancelled { routeMap = map }
        }
        // Read again when the plan's course changes, or after a reload (a rename on the Courses side).
        .task(id: CourseKey(courseID: planCourseID, revision: viewModel.revision)) {
            course = await CourseViewModel.loaded(
                course, courseID: planCourseID, model: viewModel.model,
                makeMap: ActivityRouteSource.courseMapMaker(routeSource))
        }
        .courseCardDestinations($courseDestination, viewModel: shownCourse)
        .sheet(isPresented: $isShowingRouteMap) {
            if let routeMap {
                MacRouteMapSheet(title: entry.title, map: routeMap)
            }
        }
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

    /// The map and the elevation profile, on every tab. A click on the map opens it larger; one on the profile shows
    /// the Elevation tab.
    @ViewBuilder
    private var pinnedTop: some View {
        switch details?.content {
        case .completed(let completed):
            if let routeMap {
                mapPreview(routeMap, label: "Map of the route") { isShowingRouteMap = true }
            }
            if let elevation = completed.activity.elevation {
                profileButton {
                    ActivityElevationChart(viewModel: completed.activity, elevation: elevation, height: 64)
                }
            }
        case .planned:
            if let map = shownCourse?.map {
                mapPreview(map, label: "Map of the course") { courseDestination = .map }
            }
            if let elevation = shownCourse?.elevation {
                profileButton { CourseElevationChart(elevation: elevation, height: 64) }
            }
        case nil:
            EmptyView()
        }
    }

    /// A still map, so it doesn't take the scrolling of the tab under it; a click opens it larger, to pan and zoom.
    private func mapPreview(_ map: RouteMapViewModel, label: String, open: @escaping () -> Void) -> some View {
        Button(action: open) {
            Color.clear
                .frame(height: 180)
                .overlay { RouteMapView(viewModel: map, showsLabels: false).allowsHitTesting(false) }
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityHint("Opens the map larger.")
    }

    private func profileButton(@ViewBuilder chart: () -> some View) -> some View {
        Button {
            chosenTab = .elevation
        } label: {
            chart()
                .padding(.horizontal)
                .padding(.top, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show the elevation")
        .accessibilityHint("Shows the Elevation tab.")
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
                viewModel: viewModel, entry: entry, completed: completed, date: dateText(withTime: true),
                hasRoute: routeMap != nil)
        case .heartRate:
            ActivityHeartRateDetailScreen(viewModel: activity)
        case .pace:
            if let measure {
                ActivityPaceDetailScreen(
                    viewModel: activity, measure: measure,
                    averageText: activity.figures(sport: activity.activity.sport)
                        .first { $0.kind == .pace || $0.kind == .speed }?.value,
                    system: .deviceDefault)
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
        case .heartRate, .pace, .splits, .dynamics:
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
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if let sport {
                Text(sport)
                    .font(.title3)
                    .foregroundStyle(sportTint ?? .secondary)
            }
            Text(date)
                .foregroundStyle(.secondary)
            if let note {
                Text(note).font(.callout.weight(.semibold))
            }
            if !tags.isEmpty {
                TagFlowLayout {
                    ForEach(tags, id: \.self) { tag in
                        Text(tag.displayName)
                            .font(.footnote.weight(.semibold))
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
    let viewModel: MonthCalendarViewModel
    let entry: MonthCalendarViewModel.Entry
    let completed: MonthCalendarViewModel.EntryDetails.Completed
    let date: String
    /// Whether the route is shown, so a course can be made of it (IOS-164).
    let hasRoute: Bool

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
            ActivityDetailsGrid(
                figures: activity.figures(sport: sport), footnote: activity.loadFootnote, shoeName: activity.shoeName)
            if let notes = activity.activity.notes {
                Section("Notes") { Text(notes) }
            }
            if let name = completed.plannedName {
                Section("Planned Workout") { LabeledContent("Completes", value: name) }
            }
            if hasRoute {
                Section {
                    // To run it again (IOS-164): the course is then selected and shown here.
                    Button("Save as Course") {
                        Task { await viewModel.saveCourse(fromActivityID: activity.activity.id, named: entry.title) }
                    }
                    .disabled(viewModel.courses.isImporting)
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
                    Text(CourseHeightsCredit.text).font(.footnote).foregroundStyle(.secondary)
                }
            }
        case .loading:
            EmptyView()
        }
    }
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
#endif
