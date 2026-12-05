#if os(macOS)
import SwiftUI

/// The sidebar left of the calendar: the races, goals, plans and phases (MAC-105, MAC-106), the workout
/// library (MAC-104), or the errors and warnings in what is planned (MAC-109), chosen with the icons at its
/// top.
struct LibraryPanel: View {
    enum Tab: String, CaseIterable {
        case plans, workouts, issues

        var title: String {
            switch self {
            case .plans: "Plans"
            case .workouts: "Workouts"
            case .issues: "Issues"
            }
        }

        var symbolName: String {
            switch self {
            case .plans: "list.bullet.rectangle"
            case .workouts: "figure.run"
            case .issues: "exclamationmark.triangle"
            }
        }
    }

    let viewModel: MonthCalendarViewModel
    @Binding var drag: CalendarDrag?
    @AppStorage("libraryPanelTab") private var tab = Tab.plans
    /// Leaves archived, cancelled and finished plans, and past races, out of the Plans side.
    @AppStorage("showsOnlyCurrentPlans") private var showsOnlyCurrent = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            switch tab {
            case .plans: PlansSidebar(viewModel: viewModel, showsOnlyCurrent: showsOnlyCurrent)
            case .workouts: WorkoutLibraryPanel(viewModel: viewModel, drag: $drag)
            case .issues: PlanIssuesPanel(viewModel: viewModel)
            }
        }
        // One ground under the icons and whichever side is shown.
        .background(SidebarBackground())
        // Here, whichever side is shown: the inspector reads the library too. Again after a reload of the
        // calendar, since how often a workout is planned may have changed.
        .task(id: viewModel.revision) { await viewModel.reloadLibrary() }
        // Also whichever side is shown: the Issues icon says whether there are any.
        .task(id: viewModel.revision) { await viewModel.reloadIssues() }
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
            case .issues:
                Text(viewModel.issueSummary)
                    .font(.callout)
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
