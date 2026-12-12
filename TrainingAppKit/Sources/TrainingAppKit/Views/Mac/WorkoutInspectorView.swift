#if os(macOS)
import SwiftUI
import TrainingCore

/// The inspector on the workout selected in the calendar (MAC-104): everything there is to see about it.
/// A plan not yet done is changed right here, and each change saved as it is made.
struct WorkoutInspectorView: View {
    let viewModel: MonthCalendarViewModel
    let entry: MonthCalendarViewModel.Entry
    @State private var details: MonthCalendarViewModel.EntryDetails?
    @State private var hasRead = false
    /// The recorded step picked among the cards, shown on the charts.
    @State private var highlightedStepID: Int?
    @Environment(\.activityRouteSource) private var routeSource
    /// The map of a completed workout's route (MVP4-107, part b); `nil` without a route.
    @State private var routeMap: RouteMapViewModel?
    @State private var isShowingRouteMap = false
    /// The course of a plan not yet done (IOS-159): its own, else its race day's; `nil` without one.
    @State private var course: CourseViewModel?
    @State private var courseDestination: CourseCardDestination?

    var body: some View {
        Group {
            if let edit = viewModel.edit(for: entry) {
                PlanEditorView(
                    viewModel: viewModel, entry: entry, edit: edit, details: details, course: shownCourse,
                    courseDestination: $courseDestination)
                    // A new form for a new editor: nothing of the old one's stays.
                    .id(ObjectIdentifier(edit))
            } else {
                details(of: entry)
            }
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

    private struct CourseKey: Equatable {
        let courseID: UUID?
        let revision: Int
    }

    /// The completed workout shown, whose route is put on a map. Reading the route puts the blocks its map lacks
    /// first in line to be built.
    private var completedActivityID: UUID? {
        guard case .completed(let completed) = details?.content else { return nil }
        return completed.activity.activity.id
    }

    /// The route at the top of a completed workout: a still map, because it would take the inspector's scrolling.
    /// A click opens it larger, to pan and zoom.
    private func routeMapPreview(_ map: RouteMapViewModel) -> some View {
        Button {
            isShowingRouteMap = true
        } label: {
            Color.clear
                .frame(height: 220)
                .overlay { RouteMapView(viewModel: map, showsLabels: false).allowsHitTesting(false) }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Map of the route")
        .accessibilityHint("Opens the map larger.")
    }

    private func details(of entry: MonthCalendarViewModel.Entry) -> some View {
        ScrollView {
            content
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private struct ReadKey: Equatable {
        let entry: MonthCalendarViewModel.Entry
        let revision: Int
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label(entry.title, systemImage: entry.symbolName).font(.headline)
                if let details {
                    Text(details.date, format: dateFormat(withTime: entry.status == .completed))
                        .foregroundStyle(.secondary)
                }
                if let note = entry.status.note {
                    Text(note).font(.callout.weight(.semibold))
                }
            }
            switch details?.content {
            case .completed(let completed):
                completedContent(completed)
            case .planned(let planned):
                plannedContent(planned)
            case nil:
                if hasRead {
                    Text("This workout couldn't be read. It may no longer be there.")
                } else {
                    ProgressView()
                }
            }
        }
    }

    private func dateFormat(withTime: Bool) -> Date.FormatStyle {
        let calendar = viewModel.calendar
        let day = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.wide).year()
        return withTime ? day.hour().minute() : day
    }

    @ViewBuilder private func plannedContent(_ planned: MonthCalendarViewModel.EntryDetails.Planned) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            row("Planned", entry.figures)
            if let load = planned.load {
                let text = "\(Int(load.rounded()))"
                row("Training Load (TRIMP)", text, spoken: EstimateMarker.spoken(text, isEstimated: planned.isLoadEstimated))
            }
        }
        if entry.status == .doneNotUploaded {
            Text("The figures are the plan's. The workout's own arrive with an upload from the iPhone.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        if planned.isWorkoutMissing {
            Text("This plan's workout is no longer in the library.")
        } else {
            section("Steps") { WorkoutStepCardList(blocks: planned.steps) }
        }
        if let course = shownCourse {
            CourseCardsSection(viewModel: course, destination: $courseDestination)
        }
    }

    @ViewBuilder private func completedContent(_ completed: MonthCalendarViewModel.EntryDetails.Completed) -> some View {
        let activity = completed.activity
        if let routeMap {
            routeMapPreview(routeMap)
            // To run it again (IOS-164): the course is then selected and shown here.
            Button("Save as Course") {
                Task { await viewModel.saveCourse(fromActivityID: activity.activity.id, named: entry.title) }
            }
            .disabled(viewModel.courses.isImporting)
        }
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            row("Sport", activity.activity.sport.displayName)
            if let venue = activity.activity.venue {
                row("Venue", venue.displayName)
            }
            if let name = completed.plannedName {
                row("Completes", name)
            }
            row("Duration", activity.durationText)
            if let meters = activity.summary.distanceMeters {
                row("Distance", activity.distanceText(meters))
            }
            if let heartRate = activity.summary.averageHeartRateBPM {
                row("Average Heart Rate", "\(Int(heartRate.rounded())) bpm")
            }
            if activity.summary.load.confidence > 0 {
                row(
                    "Training Load (TRIMP)", activity.loadText,
                    spoken: EstimateMarker.spoken(activity.loadText, isEstimated: activity.isLoadEstimated)
                )
            }
        }
        if activity.summary.load.confidence <= 0 {
            Text("Load could not be computed for this activity.").foregroundStyle(.secondary)
        } else if activity.isLoadFromPerceivedEffort {
            Text("Load estimated from relative effort rather than heart rate.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        if activity.chartData.hasHeartRate {
            section("Heart Rate Over Time") {
                ActivityHeartRateChart(data: activity.chartData, highlightedStepID: highlightedStepID)
                ActivityStepLegend(steps: activity.chartData.steps)
            }
        }
        if activity.chartData.hasPace {
            section(DistanceSystem.deviceDefault == .metric ? "Pace Over Time (min/km)" : "Pace Over Time (min/mi)") {
                ActivityPaceChart(
                    data: activity.chartData, distanceSystem: .deviceDefault, highlightedStepID: highlightedStepID
                )
            }
        }
        if activity.summary.timeInZone.total > 0 {
            section("Time in Zone") {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                    ForEach(activity.heartRateZoneRows) { row in
                        GridRow {
                            HStack(spacing: 6) {
                                Circle().fill(row.zone?.color ?? .gray).frame(width: 8, height: 8).accessibilityHidden(true)
                                Text(row.title)
                            }
                            Text(activity.zoneText(zone: row.id))
                        }
                    }
                }
                Text(activity.polarizedText).font(.callout).foregroundStyle(.secondary)
            }
        }
        if !completed.steps.isEmpty {
            section(completed.stepsAreRecorded ? "Recorded Steps" : "Planned Steps") {
                WorkoutStepCardList(
                    blocks: completed.steps,
                    selection: completed.stepsAreRecorded ? $highlightedStepID : nil,
                    afterPlan: completed.after
                )
            }
        }
    }

    private func row(_ label: String, _ value: String, spoken: String? = nil) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).accessibilityLabel(spoken ?? value)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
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

/// A plan not yet done in the inspector: the fields of the iPhone's sheet, saved as they are changed, and
/// the steps they give.
private struct PlanEditorView: View {
    let viewModel: MonthCalendarViewModel
    let entry: MonthCalendarViewModel.Entry
    let edit: MonthCalendarViewModel.PlanEdit
    let details: MonthCalendarViewModel.EntryDetails?
    /// The plan's course with its cards (IOS-159), read by the inspector.
    let course: CourseViewModel?
    @Binding var courseDestination: CourseCardDestination?

    private var editor: PlannedWorkoutSheetViewModel { edit.editor }

    var body: some View {
        Form {
            Section {
                Label(entry.title, systemImage: entry.symbolName).font(.headline)
                if let note = entry.status.note {
                    Text(note).font(.callout.weight(.semibold))
                }
            }
            PlannedWorkoutFormFields(viewModel: editor)
                .environment(\.planFieldsCommit, save)
            if case .planned(let planned) = details?.content, !planned.steps.isEmpty {
                Section("Steps") { WorkoutStepCardList(blocks: planned.steps) }
            }
            if let course {
                CourseCardsSection(viewModel: course, destination: $courseDestination)
            }
        }
        .formStyle(.grouped)
        // The date picker shows the athlete's days, as the calendar does.
        .environment(\.timeZone, viewModel.calendar.timeZone)
        // The fields without an end to their editing.
        .onChange(of: editor.date) { save() }
        .onChange(of: editor.venue) { save() }
        .onChange(of: editor.loadOverride) { save() }
        // A name still being typed when another workout is clicked.
        .onDisappear { save() }
    }

    private func save() {
        Task { await viewModel.save(edit) }
    }
}
#endif
