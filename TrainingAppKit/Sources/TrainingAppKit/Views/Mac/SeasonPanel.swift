#if os(macOS)
import SwiftUI
import TrainingCore

/// The season beside the calendar (MAC-106): the training plans, the one in use first, and the cycles of
/// the one picked as an outline. A click shows a plan or cycle in the inspector, and a cycle's first month
/// in the calendar. New plans are made on the iPhone until the Mac has the plan generator.
struct SeasonPanel: View {
    let viewModel: MonthCalendarViewModel
    /// The cycles whose insides are folded away.
    @State private var collapsed: Set<UUID> = []

    var body: some View {
        let outline = viewModel.cycleOutline(collapsed: collapsed)
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                header("Training Plans")
                if viewModel.seasonPlans.entries.isEmpty {
                    empty("No plans yet. Planning a workout starts one; a season is made on the iPhone.")
                }
                ForEach(viewModel.seasonPlans.entries) { planRow($0) }
                if let shown = viewModel.shownPlan {
                    header("Cycles in \(shown.plan.name)")
                        .padding(.top, 8)
                    if outline.isEmpty { empty("This plan has no cycles") }
                    ForEach(outline) { cycleRow($0) }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
        }
        .frame(maxHeight: .infinity)
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .padding(.horizontal, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
    }

    private func planRow(_ entry: PlansViewModel.Entry) -> some View {
        let isSelected = viewModel.selectedPlanID == entry.id
        let select = { _ = Task { await viewModel.select(trainingPlanID: entry.id) } }
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: entry.isActive ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(entry.isActive ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.plan.name)
                    .fontWeight(viewModel.shownPlanID == entry.id ? .semibold : .regular)
                    .lineLimit(2)
                Text("\(entry.plan.status.displayName) · \(PlanText.summary(of: entry))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .seasonRow(isSelected: isSelected, select: select)
        .contextMenu { PlanActions(viewModel: viewModel, entry: entry) }
        .help(entry.plan.name)
    }

    private func cycleRow(_ node: MonthCalendarViewModel.CycleNode) -> some View {
        let cycle = node.cycle
        let isSelected = viewModel.selectedCycleID == cycle.id
        let isNow = cycle.level == .micro && viewModel.isCurrent(cycle)
        let isCollapsed = collapsed.contains(cycle.id)
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            if node.hasChildren {
                Button(isCollapsed ? "Show Cycles Inside" : "Hide Cycles Inside",
                       systemImage: isCollapsed ? "chevron.right" : "chevron.down") {
                    collapsed.formSymmetricDifference([cycle.id])
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .frame(width: 14)
            } else {
                Color.clear.frame(width: 14, height: 1)
            }
            RoundedRectangle(cornerRadius: 2)
                .fill(cycle.phase.color)
                .frame(width: 4, height: 12)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(node.name)
                    .fontWeight(isNow ? .bold : .regular)
                    .lineLimit(2)
                Text("\(cycle.phase.title) · \(viewModel.shortDates(of: cycle))\(isNow ? " · now" : "")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.leading, CGFloat(node.depth) * 12)
        .seasonRow(isSelected: isSelected, select: { Task { await viewModel.show(cycleID: cycle.id) } })
        .help(node.name)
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

private extension View {
    /// A row of the Season side: highlighted when selected, and one element to VoiceOver.
    func seasonRow(isSelected: Bool, select: @escaping () -> Void) -> some View {
        font(.callout)
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
            .onTapGesture(perform: select)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default, select)
    }
}
#endif
