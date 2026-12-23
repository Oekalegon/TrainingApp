import SwiftUI
import TrainingCore

/// Power Zones (IOS-180): the threshold power in effect for each sport and power source, and the history of each with
/// the date it took effect. The athlete adds one from a date with the toolbar button (or taps a row to change that
/// entry) and swipes a row to delete it. The zones are fractions of the threshold: Stryd's five for running, Coggan's
/// seven for cycling. The power card and detail screen colour an activity by the zones in effect on its date.
struct PowerZonesView: View {
    let viewModel: AthleteViewModel
    let microCycleViewModel: MicroCycleViewModel
    @State private var editing: PowerThresholdDraft?
    @State private var isShowingError = false
    /// The entry a swipe asked to delete, until the athlete confirms.
    @State private var pendingDelete: PowerThresholdSettings?

    var body: some View {
        List {
            if viewModel.powerThresholdHistory.isEmpty {
                Section {
                    Text("No threshold power yet. Add one to see your power in zones.")
                        .foregroundStyle(.secondary)
                } footer: {
                    Text("A threshold power is the most you can hold for about 30 to 60 minutes.")
                }
            }
            ForEach(groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.entries, id: \.effectiveDate) { entry in
                        row(entry)
                    }
                }
            }
        }
        .navigationTitle(MoreRoute.powerZones.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Threshold", systemImage: "plus") {
                    editing = PowerThresholdDraft(athlete: viewModel.athlete, effectiveDate: .now)
                }
            }
        }
        .sheet(item: Binding(
            get: { editing.map(EditingDraft.init) },
            set: { editing = $0?.draft }
        )) { item in
            PowerThresholdSheet(draft: item.draft) { draft in
                await microCycleViewModel.recordPowerThreshold(draft.settings)
            }
        }
        .modifier(DeleteEntryConfirmation(pending: $pendingDelete) { entry in
            let others = viewModel.powerThresholdHistory.filter { $0.sport == entry.sport && $0.powerSource == entry.powerSource }
            return AthleteViewModel.deleteMessage(
                of: "\(Int(entry.thresholdWatts.rounded())) W for \(entry.sport.displayName) · \(entry.powerSource.displayName)",
                from: dateText(entry.effectiveDate), isLast: others.count == 1)
        } delete: { entry in
            if await !microCycleViewModel.removePowerThreshold(sport: entry.sport, source: entry.powerSource, on: entry.effectiveDate) {
                isShowingError = true
            }
        })
        .alert("Couldn't Save", isPresented: $isShowingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The change couldn't be saved. Try again.")
        }
    }

    /// The entries grouped by sport and power source, newest first within a group.
    private var groups: [(title: String, entries: [PowerThresholdSettings])] {
        var result: [(title: String, entries: [PowerThresholdSettings])] = []
        for entry in viewModel.powerThresholdHistory {
            let title = "\(entry.sport.displayName) · \(entry.powerSource.displayName)"
            if let index = result.firstIndex(where: { $0.title == title }) {
                result[index].entries.append(entry)
            } else {
                result.append((title, [entry]))
            }
        }
        return result
    }

    private func row(_ entry: PowerThresholdSettings) -> some View {
        Button {
            editing = PowerThresholdDraft(
                editing: entry, effectiveDate: AthleteViewModel.editingDate(for: entry.effectiveDate))
        } label: {
            LabeledContent {
                VStack(alignment: .trailing) {
                    Text("\(Int(entry.thresholdWatts.rounded())) W")
                    Text(entry.source.displayName).appFont(.caption).foregroundStyle(.secondary)
                }
            } label: {
                Text(dateText(entry.effectiveDate))
            }
        }
        .foregroundStyle(.primary)
        .swipeActions {
            AskingDeleteButton { pendingDelete = entry }
        }
    }

    private func dateText(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: viewModel.athlete.timeZone).day().month(.abbreviated).year())
    }

    /// Wraps a draft for `.sheet(item:)`, which needs an `Identifiable` item.
    private struct EditingDraft: Identifiable {
        let draft: PowerThresholdDraft
        var id: String { "\(draft.sport.displayName)-\(draft.powerSource.rawValue)-\(draft.effectiveDate.timeIntervalSince1970)" }
    }
}
