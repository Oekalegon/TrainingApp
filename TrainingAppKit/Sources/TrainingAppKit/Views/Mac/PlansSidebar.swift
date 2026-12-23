#if os(macOS)
import SwiftUI
import TrainingCore

/// The Plans side of the sidebar (MAC-106), a source list as in Mail: the races, the goals (MAC-105), the
/// training plans, and the picked plan's phases with their meso- and micro-cycles, each with what it has
/// planned and done. A click shows a race, goal, plan or cycle in the inspector; one on a race, phase or
/// cycle also shows its first month.
struct PlansSidebar: View {
    let viewModel: MonthCalendarViewModel
    let showsOnlyCurrent: Bool
    /// The phases and meso-cycles opened or closed by hand; the others are open when they hold today or
    /// the selection.
    @State private var expansion: [UUID: Bool] = [:]
    @AppStorage("showsRacesSection") private var showsRaces = true
    @AppStorage("showsGoalsSection") private var showsGoals = true
    @AppStorage("showsPlansSection") private var showsPlans = true
    @AppStorage("showsPhasesSection") private var showsPhases = true
    @AppStorage("showsPastRaces") private var showsPast = false

    enum Item: Hashable {
        case race(UUID), goal(UUID), plan(UUID), cycle(UUID)
    }

    var body: some View {
        List(selection: selection) {
            races
            goals
            plans
            if let shown = viewModel.shownPlan { phases(of: shown) }
        }
        .listStyle(.sidebar)
        // The panel's ground, the same as under the icons above.
        .scrollContentBackground(.hidden)
        .onDeleteCommand { Task { await viewModel.deleteSelected() } }
        .onChange(of: showsOnlyCurrent, initial: true) {
            Task { await viewModel.showListedPlan(currentOnly: showsOnlyCurrent) }
        }
        // A plan can leave the list, by being archived, without the filter changing.
        .onChange(of: listing) {
            Task { await viewModel.showListedPlan(currentOnly: showsOnlyCurrent, keepingSelection: true) }
        }
    }

    /// What decides whether the shown plan has to give way to a listed one.
    private struct Listing: Equatable {
        let plans: [UUID]
        let selected: Item?
    }

    private var listing: Listing {
        Listing(plans: viewModel.listedPlans(currentOnly: showsOnlyCurrent).map(\.id), selected: selection.wrappedValue)
    }

    private var selection: Binding<Item?> {
        Binding {
            viewModel.selectedRaceID.map(Item.race) ?? viewModel.selectedGoalID.map(Item.goal)
                ?? viewModel.selectedPlanID.map(Item.plan)
                ?? viewModel.selectedCycleID.map(Item.cycle)
        } set: { item in
            guard let item else { return }
            viewModel.keepsSidebarFocus = true
            Task {
                switch item {
                case .race(let id): await viewModel.show(raceID: id)
                case .goal(let id): viewModel.select(goalID: id)
                case .plan(let id): await viewModel.select(trainingPlanID: id)
                case .cycle(let id): await viewModel.show(cycleID: id)
                }
            }
        }
    }

    // MARK: - Sections

    private var races: some View {
        let upcoming = viewModel.upcomingRaces()
        let past = showsOnlyCurrent ? [] : viewModel.pastRaces()
        return Section(isExpanded: $showsRaces) {
            if upcoming.isEmpty { empty("No races to come") }
            ForEach(upcoming) { raceRow($0) }
            if !past.isEmpty {
                DisclosureGroup("Past Races", isExpanded: $showsPast) {
                    ForEach(past) { raceRow($0) }
                }
                .foregroundStyle(.secondary)
            }
        } header: {
            header("Races")
        }
    }

    private var goals: some View {
        Section(isExpanded: $showsGoals) {
            if viewModel.allGoals.isEmpty { empty("No goals") }
            ForEach(viewModel.allGoals) { goalRow($0) }
        } header: {
            header("Goals")
        }
    }

    private var plans: some View {
        let listed = viewModel.listedPlans(currentOnly: showsOnlyCurrent)
        return Section(isExpanded: $showsPlans) {
            if listed.isEmpty {
                empty(viewModel.seasonPlans.entries.isEmpty ? "No plans. Planning a workout starts one." : "No current plans")
            }
            ForEach(listed) { planRow($0) }
        } header: {
            header("Training Plans")
        }
    }

    private func phases(of shown: PlansViewModel.Entry) -> some View {
        let outline = viewModel.phaseOutline()
        return Section(isExpanded: $showsPhases) {
            // Nothing while the cycles are still being read.
            if outline.isEmpty, viewModel.seasonCyclesPlanID == viewModel.shownPlanID { empty("This plan has no cycles") }
            ForEach(outline) { phaseRow($0) }
        } header: {
            header(shown.plan.name)
        }
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .appFont(.title3.weight(.semibold))
            .foregroundStyle(.primary)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .appFont(.callout)
            .foregroundStyle(.secondary)
            .selectionDisabled()
    }

    // MARK: - Rows

    private func raceRow(_ race: Race) -> some View {
        Label {
            HStack(spacing: 6) {
                Text(race.name).appFont(.body).lineLimit(1)
                Spacer(minLength: 4)
                Text(viewModel.countdown(to: race)).appFont(.caption).foregroundStyle(.secondary).fixedSize()
            }
        } icon: {
            Image(systemName: race.priority.markerSymbolName)
        }
        .tag(Item.race(race.id))
        .help("\(race.name), \(viewModel.timing(of: race))")
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(race.priority.displayName) race")
        .contextMenu {
            Button("Delete", role: .destructive) { Task { await viewModel.delete(raceID: race.id) } }
        }
    }

    private func goalRow(_ goal: Goal) -> some View {
        let summary = goal.summary()
        return Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(goal.name).appFont(.body).lineLimit(1)
                if !summary.isEmpty {
                    Text(summary).appFont(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        } icon: {
            Image(systemName: "target")
        }
        .tag(Item.goal(goal.id))
        .help(summary.isEmpty ? goal.name : "\(goal.name): \(summary)")
        .accessibilityElement(children: .combine)
        .accessibilityValue("Goal")
        .contextMenu {
            Button("Delete", role: .destructive) { Task { await viewModel.delete(goalID: goal.id) } }
        }
    }

    private func planRow(_ entry: PlansViewModel.Entry) -> some View {
        Label {
            HStack(spacing: 6) {
                Text(entry.plan.name)
                    .appFont(.body)
                    .fontWeight(viewModel.shownPlanID == entry.id ? .semibold : .regular)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(entry.workoutCount)").appFont(.callout).foregroundStyle(.secondary).fixedSize()
            }
        } icon: {
            Image(systemName: entry.plan.status.symbolName)
        }
        .tag(Item.plan(entry.id))
        .help("\(entry.plan.name): \(entry.plan.status.displayName), \(PlanText.summary(of: entry))")
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(entry.plan.status.displayName), \(PlanText.summary(of: entry))")
        .contextMenu { PlanActions(viewModel: viewModel, entry: entry) }
    }

    private func phaseRow(_ node: MonthCalendarViewModel.PhaseNode) -> some View {
        DisclosureGroup(isExpanded: expanded(node.id, holding: node.cycles, range: node.dateRange)) {
            ForEach(node.cycles) { mesoRow($0) }
        } label: {
            // Not a stored record, so nothing to select: a click opens it and shows its first month.
            Button {
                expansion[node.id] = true
                Task { await viewModel.showMonth(of: node.dateRange) }
            } label: {
                cycleLabel(
                    node.phase.title, symbol: "square.stack.3d.up.fill", color: node.phase.color, range: node.dateRange
                )
            }
            .buttonStyle(.plain)
            .selectionDisabled()
        }
    }

    @ViewBuilder private func mesoRow(_ node: MonthCalendarViewModel.CycleNode) -> some View {
        if node.children.isEmpty {
            cycleRow(node)
        } else {
            DisclosureGroup(isExpanded: expanded(node.id, holding: node.children, range: node.cycle.dateRange)) {
                ForEach(node.children) { cycleRow($0) }
            } label: {
                label(node).tag(Item.cycle(node.id))
            }
        }
    }

    private func cycleRow(_ node: MonthCalendarViewModel.CycleNode) -> some View {
        label(node).tag(Item.cycle(node.id))
    }

    private func label(_ node: MonthCalendarViewModel.CycleNode) -> some View {
        cycleLabel(
            node.name, symbol: node.cycle.level == .micro ? "calendar" : "rectangle.split.3x1",
            color: node.cycle.phase.color, range: node.cycle.dateRange, role: node.cycle.loadRole,
            isRecovery: node.cycle.isRecoveryMicro, isSelected: viewModel.selectedCycleID == node.id
        )
    }

    /// A phase's or cycle's row: its name, with a micro-cycle's load after it, its dates under it, and at its end what was done and
    /// what is planned in it. The one today lies in is written bold on a tinted ground, and a recovery
    /// micro-cycle's icon and figures, though not its name, are in the secondary colour.
    private func cycleLabel(
        _ name: String, symbol: String, color: Color, range: ClosedRange<Date>, role: MicroLoadRole? = nil,
        isRecovery: Bool = false, isSelected: Bool = false
    ) -> some View {
        let style: HierarchicalShapeStyle = isRecovery ? .secondary : .primary
        let isNow = viewModel.isCurrent(range)
        let figures = viewModel.figures(in: range)
        let done = figures.done.map(Self.text) ?? ""
        let planned = Self.text(figures.planned)
        let doneLines = figures.done.map { Self.lines($0, mark: "✓ ") } ?? []
        let plannedLines = Self.lines(figures.planned)
        // Build is what a micro-cycle usually is, so only another load is named.
        let load = role.flatMap { $0 == .build ? nil : $0.rawValue.capitalized } ?? ""
        let title = VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(name).fontWeight(isNow ? .bold : .regular).appFont(.body)
                if !load.isEmpty {
                    Text(load).appFont(.caption).foregroundStyle(.secondary)
                }
            }
            Text(viewModel.shortDates(range)).appFont(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        // Not a Label: the icon, the name and the first line of figures stand on one baseline.
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(isRecovery ? AnyShapeStyle(.secondary) : AnyShapeStyle(color))
                .frame(width: 20)
            // A narrow sidebar leaves out the planned figures beside done ones before it cuts the name short.
            ViewThatFits(in: .horizontal) {
                row(title.fixedSize(), done: doneLines, planned: plannedLines, style: style)
                row(title.fixedSize(), done: doneLines, planned: doneLines.isEmpty ? plannedLines : [], style: style)
                row(title, done: doneLines, planned: doneLines.isEmpty ? plannedLines : [], style: style)
            }
        }
        .padding(.vertical, 1)
        .padding(.horizontal, 3)
        .background(isNow && !isSelected ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .help(
            [name, load, viewModel.dates(range), done.isEmpty ? "" : "done \(done)", planned.isEmpty ? "" : "planned \(planned)"]
                .filter { !$0.isEmpty }.joined(separator: ", ")
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [name, load.isEmpty ? "" : "\(load) load", viewModel.dates(range), isNow ? "current" : "", done.isEmpty ? "" : "done \(done)",
             planned.isEmpty ? "" : "planned \(EstimateMarker.spoken(planned, isEstimated: figures.planned.isEstimated))"]
                .filter { !$0.isEmpty }.joined(separator: ", ")
        )
    }

    /// What was done and what is planned side by side, each with its time above its distance.
    private func row(
        _ title: some View, done: [String], planned: [String], style: HierarchicalShapeStyle
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            title
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                column(done).foregroundStyle(style)
                column(planned).foregroundStyle(.secondary)
            }
            .appFont(.callout)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
        }
    }

    @ViewBuilder private func column(_ lines: [String]) -> some View {
        if !lines.isEmpty {
            VStack(alignment: .trailing, spacing: 1) {
                ForEach(lines, id: \.self) { Text($0) }
            }
        }
    }

    private static func text(_ totals: MonthCalendarViewModel.Totals) -> String {
        MonthCalendarFormat.compactFigures(
            duration: totals.duration, distanceMeters: totals.distanceMeters
        )
    }

    /// The time and the distance, the first one marked.
    private static func lines(_ totals: MonthCalendarViewModel.Totals, mark: String = "") -> [String] {
        MonthCalendarFormat.compactFigureParts(duration: totals.duration, distanceMeters: totals.distanceMeters)
            .enumerated()
            .map { ($0.offset == 0 ? mark : "") + $0.element }
    }

    private func expanded(
        _ id: UUID, holding children: [MonthCalendarViewModel.CycleNode], range: ClosedRange<Date>
    ) -> Binding<Bool> {
        Binding {
            expansion[id] ?? (viewModel.isCurrent(range) || holdsSelection(children))
        } set: {
            expansion[id] = $0
        }
    }

    private func holdsSelection(_ nodes: [MonthCalendarViewModel.CycleNode]) -> Bool {
        nodes.contains { $0.id == viewModel.selectedCycleID || holdsSelection($0.children) }
    }
}

/// What can be done with a training plan, in its context menu and its inspector.
struct PlanActions: View {
    let viewModel: MonthCalendarViewModel
    let entry: PlansViewModel.Entry

    var body: some View {
        Group {
            if !entry.isActive {
                Button("Activate") { Task { await viewModel.activate(trainingPlanID: entry.id) } }
            }
            Button("Rename") { Task { await viewModel.askToRename(trainingPlanID: entry.id) } }
            Button("Duplicate") { Task { await viewModel.duplicate(trainingPlanID: entry.id) } }
            if entry.plan.status != .archived {
                Button("Archive") { Task { await viewModel.archive(trainingPlanID: entry.id) } }
            }
            Divider()
            Button("Delete…", role: .destructive) { viewModel.askToDelete(trainingPlanID: entry.id) }
                .disabled(!viewModel.canDelete(entry))
        }
        .disabled(viewModel.seasonPlans.isWorking)
    }
}

private extension PlanStatus {
    var symbolName: String {
        switch self {
        case .active: "checkmark.circle.fill"
        case .draft: "pencil.circle"
        case .archived: "archivebox"
        case .cancelled: "xmark.circle"
        }
    }
}
#endif
