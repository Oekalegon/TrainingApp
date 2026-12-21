import GeoCore
import SwiftUI
import TrainingCore

/// The screen pushed when a planned activity's card is tapped (MVP2-38; a sheet until IOS-117), in the activity screen's
/// design (IOS-166, `docs/design/planned-workout-view.md`): the course's map at the top, fading into the black below
/// it, or the sport's symbol on the workout's intensity colour without a course; the name with the place, sport, day and
/// tags; a banner when the workout can't go on the Apple Watch (MVP2-122); the expected figures as the details grid,
/// a forecast or estimate grey (MVP2-8); the Steps card, the intensity profile over a compact step table that pushes
/// ``PlannedStepsDetailScreen`` (IOS-167); the course's Elevation card; and the expected time in zones (IOS-168). Edit and Delete are in the ⋯
/// menu. It is pushed onto the tab's navigation stack, so the back button closes it, and a delete pops it.
struct PlannedWorkoutDetailScreen: View {
    @State private var viewModel: PlannedWorkoutDetailViewModel
    @Environment(\.dismiss) private var dismiss
    /// The edit sheet's view model, created once when Edit is chosen and kept here for as long as
    /// the edit sheet is up. Building it inside the `.sheet` content closure instead would make a
    /// fresh one — with the plan's original parameter values — every time this view's body
    /// re-evaluates, so a slider would jump back right after being dragged.
    @State private var editor: PlannedWorkoutSheetViewModel?
    @State private var isConfirmingDelete = false
    @State private var isShowingDeleteError = false
    /// The plan's course with its elevation and map (IOS-158); made again when the plan's course changes.
    @State private var course: CourseViewModel?
    @State private var courseDestination: CourseCardDestination?
    @Environment(\.activityRouteSource) private var routeSource
    @Environment(\.activityPlaceNames) private var placeNames
    @Environment(\.plannedForecasts) private var forecasts
    /// The day's forecast under the title (IOS-169); `nil` without one.
    @State private var forecast: DayForecast?
    @State private var weatherAttribution: WeatherAttribution?
    /// The town at the course's start (IOS-166), as an activity names where it started.
    @State private var placeName: String?
    /// Whether `.task` has read the course: until then there is no header, so the name doesn't jump from the sport's
    /// picture to the map.
    @State private var hasLookedForCourse = false
    /// The height of the name and the lines under it, which ``ActivityHeader`` measures.
    @State private var headerNameHeight = 90.0
    /// The height of the bars over the header's picture, which ``ActivityHeaderBackdrop`` measures.
    @State private var headerTop = 0.0
    /// Whether the name over the header has scrolled away, so the title bar takes it over.
    @State private var isHeaderScrolledAway = false
    /// The map isn't of an activity, so an automatic map is dark by the clock, as the Map tab's (IOS-149).
    @State private var isNight = MapType.isNight(at: .now)
    /// Whether the Steps detail screen is pushed (IOS-167).
    @State private var isShowingSteps = false

    /// Kept in `@State` (set once from the initializer) so the view model survives the pushing
    /// `MicroCycleView` re-evaluating its `.navigationDestination(item:)` content — a fresh one each time would drop
    /// `isDeleting`/`deleteError` mid-operation.
    init(viewModel: PlannedWorkoutDetailViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        let summary = viewModel.summary
        let name = summary.name ?? "Planned Workout"
        List {
            if let headerPicture = headerPicture(summary) {
                ActivityHeader(
                    name: name, place: placeName, sport: viewModel.headerSport(summary),
                    sportTint: viewModel.intensity?.tint, date: viewModel.dayText, tags: viewModel.tags,
                    weather: forecast.map { ActivityWeatherLine(forecast: $0) },
                    picture: headerPicture, top: headerTop, nameHeight: $headerNameHeight
                ) {
                    courseDestination = .map
                }
            }

            // MVP2-122: the reason the plan's card shows, spelled out where there's room, as a banner under the title.
            if let reason = viewModel.watchIncompatibility {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Not on Apple Watch").font(.headline)
                            Text(reason).font(.subheadline)
                        }
                    } icon: {
                        Image(systemName: "applewatch.slash").foregroundStyle(.orange)
                    }
                }
                .listRowBackground(Color.orange.opacity(0.22))
            }

            ActivityDetailsGrid(
                figures: viewModel.figures(summary: summary, ascentMeters: loadedCourse?.elevation?.stats.gainMeters),
                footnote: viewModel.footnote(summary), title: "Expected")

            // The profile and a compact table (IOS-167); a tap pushes every step.
            if let table = viewModel.stepTable() {
                Section {
                    PlannedStepsCard(table: table) { isShowingSteps = true }
                } header: {
                    HStack(spacing: 4) {
                        Text("Steps")
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).accessibilityHidden(true)
                    }
                }
            }

            if let course = loadedCourse {
                courseSection(course)
            }

            // The planned time in each zone (IOS-168), last, as on the design's list.
            if let zones = viewModel.expectedZoneRows {
                Section {
                    PlannedZonesCard(zones: zones)
                } header: {
                    Text("Expected Time in Zones")
                } footer: {
                    Text(zones.basis)
                }
            }

            // The other times the template was done (IOS-134), after the zones.
            if let charts = viewModel.progressionCharts {
                Section {
                    TemplateProgressChartsCard(charts: charts)
                } header: {
                    Text("Other Times")
                } footer: {
                    Text(charts.basis)
                }
            } else if let hint = viewModel.progressionHint {
                Section {
                    Text(hint).foregroundStyle(.secondary)
                } header: {
                    Text("Other Times")
                }
            }

            // Apple asks for its mark and a link to the forecast's sources wherever its forecast is shown.
            if forecast != nil, let weatherAttribution {
                Section {
                    WeatherAttributionView(attribution: weatherAttribution)
                }
                .listRowBackground(Color.clear)
            }
        }
        .environment(\.defaultMinListRowHeight, 1)
        .navigationTitle(isHeaderScrolledAway && hasLookedForCourse ? name : "")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .modifier(ActivityHeaderBackdrop(
            picture: headerPicture(summary), nameHeight: headerNameHeight, top: $headerTop,
            isScrolledAway: $isHeaderScrolledAway
        ))
        .courseCardDestinations($courseDestination, viewModel: course)
        .navigationDestination(isPresented: $isShowingSteps) { PlannedStepsDetailScreen(viewModel: viewModel) }
        // The course as the plan has it now: read again after the edit sheet picks another.
        .task(id: viewModel.courseID) { await loadCourse() }
        // The runs of the same template, read again when the plan is done or moved to another workout.
        .task(id: ProgressionKey(workoutID: viewModel.plan.workoutID, activityID: viewModel.plan.completedActivityID)) {
            await viewModel.loadProgression()
        }
        // The forecast, asked again when the plan moves to another day, course or venue. The place isn't in the key: finding
        // it goes through every activity, too much for each render while the header scrolls.
        .task(id: ForecastKey(planID: viewModel.plan.id, day: viewModel.forecastDay, courseID: viewModel.courseID, venue: viewModel.summary.venue)) {
            await loadForecast()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) { moreMenu }
        }
        .sheet(isPresented: Binding(get: { editor != nil }, set: { if !$0 { editor = nil } })) {
            if let editor {
                PlannedWorkoutSheet(viewModel: editor)
            }
        }
        .alert("Delete Planned Workout?", isPresented: $isConfirmingDelete) {
            Button("Delete", role: .destructive) {
                Task {
                    if await viewModel.delete() {
                        dismiss()
                    } else {
                        isShowingDeleteError = true
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(viewModel.deletionMessage) will be removed from your plan. This can't be undone.")
        }
        .alert("Couldn't Delete Workout", isPresented: $isShowingDeleteError, presenting: viewModel.deleteError) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
        // Last, so that the header's backdrop, which draws the map, sees it (IOS-149).
        .environment(\.mapIsNight, isNight)
    }

    /// The ⋯ menu (IOS-166), as the activity screen's (IOS-119): Edit and Delete.
    private var moreMenu: some View {
        Menu("More", systemImage: "ellipsis") {
            Button("Edit…", systemImage: "pencil") { editor = viewModel.makeEditor() }
            Divider()
            Button("Delete Planned Workout", systemImage: "trash", role: .destructive) {
                isConfirmingDelete = true
            }
            .disabled(viewModel.isDeleting)
        }
    }

    /// The course, once read and still the plan's.
    private var loadedCourse: CourseViewModel? {
        guard let course, course.courseID == viewModel.courseID else { return nil }
        return course
    }

    /// The course's map, or the sport's symbol on the intensity's colour without one (or without its map on this device);
    /// `nil` until `.task` has read the course.
    private func headerPicture(_ summary: MicroCycleViewModel.PlannedCardSummary) -> ActivityHeaderPicture? {
        guard hasLookedForCourse else { return nil }
        if let map = loadedCourse?.map { return .route(map) }
        return .sport(symbolName: summary.sport.symbolName(venue: summary.venue), tint: viewModel.intensity?.tint)
    }

    /// The course's Elevation card, or why it can't be shown. The map is the picture at the top.
    @ViewBuilder
    private func courseSection(_ course: CourseViewModel) -> some View {
        switch course.state {
        case .loading:
            EmptyView()
        case .missing:
            Section("Course") {
                Text("This course isn’t on this device.").foregroundStyle(.secondary)
            }
        case .failed(let text):
            Section("Course") { Text(text).foregroundStyle(.secondary) }
        case .loaded:
            Section {
                if let elevation = course.elevation {
                    CourseElevationCard(elevation: elevation) { courseDestination = .elevation }
                } else if let text = course.noElevationText {
                    Text(text).foregroundStyle(.secondary)
                }
            } header: {
                if course.elevation != nil {
                    HStack(spacing: 4) {
                        Text("Elevation")
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).accessibilityHidden(true)
                    }
                } else {
                    Text("Elevation")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Course: \(course.name)")
                    // A drawn course's heights are the elevation model's (IOS-163), whose licence asks for the credit.
                    if course.course?.source == .drawn, course.elevation != nil { Text(CourseHeightsCredit.text) }
                }
            }
        }
    }

    /// What the runs of the template depend on: the plan moving to another workout, or being done, asks for them again.
    private struct ProgressionKey: Equatable {
        let workoutID: UUID
        let activityID: UUID?
    }

    /// What the forecast depends on: a change asks for it again.
    private struct ForecastKey: Equatable {
        let planID: UUID
        let day: DateInterval
        let courseID: UUID?
        let venue: Venue?
    }

    /// Asks for the plan's forecast at its place (IOS-169): the start of its course, of the last planned workout with a
    /// course, or of the last outdoor activity. Nothing is shown when there is no place, or no forecast.
    private func loadForecast() async {
        guard let forecasts else {
            forecastLogger.info("No forecasts: WeatherKit isn't available in this build")
            forecast = nil
            return
        }
        // `forecastPlace` logs why it has none.
        guard let place = viewModel.forecastPlace() else {
            forecast = nil
            return
        }
        let start: Coordinate?
        switch place {
        case .course(let id):
            start = (try? await viewModel.model.course(id: id))?.points.first.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
        case .activity(let id):
            start = (try? await routeSource?.route(activityID: id))?.points.first.map { Coordinate(latitude: $0.latitude, longitude: $0.longitude) }
        }
        guard let start, !Task.isCancelled else {
            if !Task.isCancelled {
                forecastLogger.info("No forecast for plan \(viewModel.plan.id, privacy: .public): the start of \(String(describing: place), privacy: .public) couldn't be read")
            }
            forecast = nil
            return
        }
        let day = viewModel.forecastDay
        let found = await forecasts.forecast(planID: viewModel.plan.id, at: start, day: day)
        guard !Task.isCancelled else { return }
        forecast = found
        if found != nil { weatherAttribution = await forecasts.attribution() }
    }

    /// Reads the plan's course, or drops the one shown when the plan has none any more, and names the town at its start.
    private func loadCourse() async {
        course = await CourseViewModel.loaded(
            course, courseID: viewModel.courseID, model: viewModel.model,
            makeMap: ActivityRouteSource.courseMapMaker(routeSource))
        hasLookedForCourse = true
        placeName = nil
        // Kept under the course's id: one course is run from the same place whatever plan it is attached to.
        if let course = loadedCourse, let placeNames, let start = course.map?.route.points.first?.coordinate {
            placeName = placeNames.cachedName(activityID: course.courseID)
            if placeName == nil {
                let name = await placeNames.name(activityID: course.courseID, start: start)
                // The lookup isn't cancelled with this task: after the edit sheet picked another course, a late answer
                // for the old one would name the new one's start.
                if loadedCourse?.courseID == course.courseID { placeName = name }
            }
        }
    }
}
