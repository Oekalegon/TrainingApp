#if os(macOS)
import SwiftUI
import TrainingCore

/// The inspector on a training plan (MAC-106): its name, saved on Return or leaving the field, its status
/// and dates, what can be done with it, and its projected form, against the plan in use for another one.
struct PlanInspectorView: View {
    let viewModel: MonthCalendarViewModel
    let planID: UUID
    @State private var name = ""
    /// The stored name the field last agreed with.
    @State private var storedName = ""
    @FocusState private var isNameFocused: Bool

    var body: some View {
        if let entry = viewModel.seasonPlans.entry(id: planID) {
            form(entry)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func form(_ entry: PlansViewModel.Entry) -> some View {
        Form {
            Section {
                Label(entry.plan.name, systemImage: "list.bullet.rectangle").appFont(.headline)
                TextField("Name", text: $name)
                    .focused($isNameFocused)
                    .onSubmit { save() }
                LabeledContent("Status", value: entry.plan.status.displayName)
                LabeledContent("Workouts", value: "\(entry.workoutCount)")
                if let span = entry.dateSpan {
                    LabeledContent("Planned", value: viewModel.dates(span))
                }
                if let race = viewModel.targetRace(of: entry.plan) {
                    LabeledContent("Target Race", value: "\(race.name), \(viewModel.timing(of: race))")
                }
            }
            Section {
                HStack {
                    PlanActions(viewModel: viewModel, entry: entry)
                }
            } footer: {
                if entry.isActive {
                    Text("Only the plan in use shows in the calendar and counts towards your form.")
                } else if !entry.canDelete {
                    Text("A plan with completed workouts is part of your history: archive it instead of deleting it.")
                }
            }
            Section("Projected Form") {
                PlanPreviewSection(viewModel: viewModel.seasonPlans, comparesToActive: !entry.isActive)
            }
        }
        .formStyle(.grouped)
        .task(id: PreviewKey(entry: entry, activeID: viewModel.seasonPlans.activeEntry?.id, revision: viewModel.revision)) {
            await viewModel.seasonPlans.loadPreview(for: entry)
        }
        // Renamed elsewhere, or by an undo: the field then shows what is stored.
        .onChange(of: entry.plan.name, initial: true) { _, stored in
            name = stored
            storedName = stored
        }
        .onChange(of: isNameFocused) { if !isNameFocused { save() } }
        .onChange(of: viewModel.newItemID, initial: true) { _, id in
            if id == planID {
                isNameFocused = true
                viewModel.newItemID = nil
            }
        }
        // A name still being typed when something else is clicked.
        .onDisappear { save() }
    }

    private struct PreviewKey: Equatable {
        let entry: PlansViewModel.Entry
        let activeID: UUID?
        let revision: Int
    }

    private func save() {
        let old = storedName
        let new = name
        guard new != old else { return }
        storedName = new.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            if await !viewModel.rename(trainingPlanID: planID, from: old, to: new) {
                let stored = viewModel.seasonPlans.entry(id: planID)?.plan.name ?? old
                name = stored
                storedName = stored
            }
        }
    }
}
#endif
