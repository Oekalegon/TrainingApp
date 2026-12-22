#if os(macOS)
import SwiftUI

/// The sidebar left of the calendar: the races, goals, plans and phases (MAC-105, MAC-106), the workout
/// library (MAC-104), the courses (IOS-159), or the errors and warnings in what is planned (MAC-109), chosen with
/// the icons at its top.
struct LibraryPanel: View {
    enum Tab: String, CaseIterable {
        case plans, workouts, courses, issues

        var title: String {
            switch self {
            case .plans: "Plans"
            case .workouts: "Workouts"
            case .courses: "Courses"
            case .issues: "Issues"
            }
        }

        var symbolName: String {
            switch self {
            case .plans: "list.bullet.rectangle"
            case .workouts: "figure.run"
            case .courses: MoreRoute.courses.systemImage
            case .issues: "exclamationmark.triangle"
            }
        }
    }

    let viewModel: MonthCalendarViewModel
    @Binding var drag: CalendarDrag?
    @AppStorage("libraryPanelTab") private var tab = Tab.plans
    /// Leaves archived, cancelled and finished plans, and past races, out of the Plans side.
    @AppStorage("showsOnlyCurrentPlans") private var showsOnlyCurrent = false
    @State private var isPickingCourses = false
    /// "New Course from Activity…" is open (IOS-164).
    @State private var isPickingActivity = false
    /// A new course is being drawn on the map (IOS-162).
    @State private var isDrawing = false
    @Environment(\.activityRouteSource) private var routeSource

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            switch tab {
            case .plans: PlansSidebar(viewModel: viewModel, showsOnlyCurrent: showsOnlyCurrent)
            case .workouts: WorkoutLibraryPanel(viewModel: viewModel, drag: $drag)
            case .courses: CoursesSidebar(viewModel: viewModel)
            case .issues: PlanIssuesPanel(viewModel: viewModel)
            }
        }
        // One ground under the icons and whichever side is shown.
        .background(SidebarBackground())
        // Here, whichever side is shown: the inspector reads the library too. Again after a reload of the
        // calendar, since how often a workout is planned may have changed.
        .task(id: viewModel.revision) { await viewModel.reloadLibrary() }
        .fileImporter(
            isPresented: $isPickingCourses, allowedContentTypes: CoursesView.gpxTypes, allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls): Task { await viewModel.importCourses(from: urls) }
            case .failure(let error): viewModel.courses.errorMessage = error.localizedDescription
            }
        }
        // A course of a done workout's track (IOS-164), selected once it is made.
        .sheet(isPresented: $isPickingActivity) {
            ActivityRoutePicker(courses: viewModel.courses) { course in
                viewModel.courses.savedCourse = nil
                viewModel.select(courseID: course.id)
            }
        }
        // A drawn course (IOS-162), selected once it is saved.
        .courseDrawing(isPresented: $isDrawing) {
            if let routeSource {
                CourseDrawingView(library: routeSource.library, courses: viewModel.courses) { course in
                    isDrawing = false
                    if let course { viewModel.select(courseID: course.id) }
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Picker("Show", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { tab in
                    Image(systemName: symbolName(of: tab))
                        .accessibilityLabel(label(of: tab))
                        .help(label(of: tab))
                        .tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 0)
            switch tab {
            case .plans:
                newMenu
                Toggle(
                    "Show Only Current and Coming",
                    systemImage: showsOnlyCurrent ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle",
                    isOn: $showsOnlyCurrent
                )
                .toggleStyle(.button)
                .buttonStyle(.borderless)
                .labelStyle(.iconOnly)
                .imageScale(.large)
                .help(showsOnlyCurrent ? "Show past races and old plans too" : "Show only current and coming plans and races")
            case .workouts:
                Button("New Workout", systemImage: "plus") { viewModel.newTemplate() }
                    .buttonStyle(.borderless)
                    .labelStyle(.iconOnly)
                    .imageScale(.large)
                    .help("Make a workout of your own (⇧⌘N)")
            case .courses:
                Menu("Add Course", systemImage: "plus") {
                    Button("Add GPX Files…") { isPickingCourses = true }
                    Button("New Course from Activity…") { isPickingActivity = true }
                    if routeSource != nil {
                        Button("Draw New Course…") { isDrawing = true }
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .labelStyle(.iconOnly)
                .imageScale(.large)
                .fixedSize()
                .disabled(viewModel.courses.isImporting)
                .help("Add a course from a GPX file or a done workout, or draw one on the map")
            case .issues:
                Text(viewModel.issueSummary)
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        // As high with the buttons as without.
        .frame(minHeight: 24)
    }

    /// The Issues icon is filled while there is something to see.
    private func symbolName(of tab: Tab) -> String {
        tab == .issues && viewModel.planIssues?.isEmpty == false ? tab.symbolName + ".fill" : tab.symbolName
    }

    private func label(of tab: Tab) -> String {
        guard tab == .issues, !viewModel.issueSummary.isEmpty else { return tab.title }
        return "\(tab.title): \(viewModel.issueSummary)"
    }

    private var newMenu: some View {
        Menu("New", systemImage: "plus") {
            Button("Plan Workout") { viewModel.startPlanning(on: viewModel.defaultPlanningDay()) }
                // Shown beside the item; the button behind the calendar answers while the menu is closed.
                .keyboardShortcut("n")
            Button("New Race") { Task { await viewModel.newRace(on: viewModel.defaultPlanningDay()) } }
            Button("New Goal") { Task { await viewModel.newGoal() } }
            Button("New Training Plan") { Task { await viewModel.newTrainingPlan() } }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .labelStyle(.iconOnly)
        .imageScale(.large)
        .fixedSize()
        .help("Plan a workout, or add a race, goal or training plan")
    }
}

/// The translucent ground of a macOS sidebar.
private struct SidebarBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
#endif
