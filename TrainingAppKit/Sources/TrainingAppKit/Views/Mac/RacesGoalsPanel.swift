#if os(macOS)
import SwiftUI
import TrainingCore

/// The athlete's races and goals beside the calendar (MAC-105): the races to come with the time left, the
/// past ones folded away, and the goals. A click shows one in the inspector, and a race's month in the
/// calendar.
struct RacesGoalsPanel: View {
    let viewModel: MonthCalendarViewModel
    @AppStorage("showsPastRaces") private var showsPast = false

    var body: some View {
        let upcoming = viewModel.upcomingRaces()
        let past = viewModel.pastRaces()
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                header("Upcoming Races", add: "New Race") {
                    Task { await viewModel.newRace(on: viewModel.defaultPlanningDay()) }
                }
                if upcoming.isEmpty { empty("No races to come") }
                ForEach(upcoming) { raceRow($0) }
                if !past.isEmpty {
                    DisclosureGroup("Past Races", isExpanded: $showsPast) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(past) { raceRow($0) }
                        }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.top, 4)
                }
                header("Goals", add: "New Goal") { Task { await viewModel.newGoal() } }
                    .padding(.top, 8)
                if viewModel.allGoals.isEmpty { empty("No goals") }
                ForEach(viewModel.allGoals) { goalRow($0) }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
        }
        .frame(maxHeight: .infinity)
    }

    private func header(_ title: String, add: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        HStack {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(add, systemImage: "plus", action: action)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help(add)
        }
        .padding(.horizontal, 6)
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
    }

    private func raceRow(_ race: Race) -> some View {
        row(
            symbol: race.priority.markerSymbolName, title: race.name, subtitle: viewModel.timing(of: race),
            spoken: "\(race.priority.displayName) race", isSelected: viewModel.selectedRaceID == race.id,
            select: { Task { await viewModel.show(raceID: race.id) } },
            delete: { Task { await viewModel.delete(raceID: race.id) } }
        )
    }

    private func goalRow(_ goal: Goal) -> some View {
        row(
            symbol: "target", title: goal.name, subtitle: goal.summary(), spoken: "Goal",
            isSelected: viewModel.selectedGoalID == goal.id,
            select: { viewModel.select(goalID: goal.id) },
            delete: { Task { await viewModel.delete(goalID: goal.id) } }
        )
    }

    private func row(
        symbol: String, title: String, subtitle: String, spoken: String, isSelected: Bool,
        select: @escaping () -> Void, delete: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).lineLimit(2)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .font(.callout)
        .foregroundStyle(.primary)
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isSelected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .contextMenu {
            Button("Show Details", action: select)
            Divider()
            Button("Delete", role: .destructive, action: delete)
        }
        .help(title)
        .accessibilityElement(children: .combine)
        .accessibilityValue(spoken)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
        .accessibilityAction(named: "Delete", delete)
    }
}
#endif
