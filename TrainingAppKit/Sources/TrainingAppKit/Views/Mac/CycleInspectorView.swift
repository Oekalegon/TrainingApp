#if os(macOS)
import SwiftUI
import TrainingCore

/// The inspector on a cycle (MAC-106): its name, phase, load role, length and notes (KIT-38). Each change is saved when it
/// is made: a picker or the length chosen, Return or leaving the name.
struct CycleInspectorView: View {
    let viewModel: MonthCalendarViewModel
    let cycleID: UUID

    var body: some View {
        Group {
            if let edit = viewModel.cycleEdit(id: cycleID) {
                // A new form for a new editor: nothing of the old one's stays.
                CycleForm(viewModel: viewModel, edit: edit).id(ObjectIdentifier(edit))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // Read again after a reload or a change: it may have changed on the iPhone or by an undo.
        .task(id: viewModel.revision) { await viewModel.openCycleEditor(id: cycleID) }
    }
}

private struct CycleForm: View {
    let viewModel: MonthCalendarViewModel
    @Bindable var edit: MonthCalendarViewModel.CycleEdit
    @FocusState private var isNameFocused: Bool
    @FocusState private var isNotesFocused: Bool

    var body: some View {
        Form {
            Section {
                Label(
                    CycleSchedule.unitNamed(edit.base.name, for: edit.base, calendar: viewModel.calendar),
                    systemImage: "calendar.day.timeline.left"
                )
                .appFont(.headline)
                Text(edit.breadcrumb).foregroundStyle(.secondary)
                if edit.base.planID != nil, edit.base.planID != viewModel.model.activeTrainingPlan?.id {
                    Text("This plan isn't in use, so its cycles don't show in the calendar.")
                        .foregroundStyle(.secondary)
                }
            }
            Section {
                TextField("Name", text: $edit.draft.name)
                    .focused($isNameFocused)
                    .onSubmit { save() }
                Picker("Phase", selection: $edit.draft.phase) {
                    ForEach(edit.phases, id: \.self) { Text($0.title).tag($0) }
                }
                if edit.base.level == .micro {
                    Picker("Load", selection: $edit.draft.loadRole) {
                        ForEach(roles, id: \.self) { Text($0.rawValue.capitalized).tag(MicroLoadRole?.some($0)) }
                    }
                }
                LabeledContent("Dates", value: viewModel.dates(of: edit.base))
                length
            } footer: {
                if edit.base.level == .meso {
                    Text("A new phase also goes to the micro-cycles in it that have the old one.")
                }
            }
            // Return is a new line, so a change is finished when the field loses focus (KIT-38).
            Section("Notes") {
                TextField("Notes", text: $edit.draft.notes, prompt: Text("Why the cycle is shaped like this"), axis: .vertical)
                    .labelsHidden()
                    .lineLimit(3...10)
                    .focused($isNotesFocused)
            }
            Section("Workouts") {
                LabeledContent("Planned") {
                    Text(figures(edit.figures.planned))
                        .accessibilityLabel(EstimateMarker.spoken(
                            figures(edit.figures.planned), isEstimated: edit.figures.planned.isEstimated
                        ))
                }
                if let done = edit.figures.done {
                    LabeledContent("Done", value: figures(done))
                }
            }
            if !edit.problems.isEmpty {
                Section {
                    ForEach(edit.problems, id: \.self) { Label($0, systemImage: "exclamationmark.circle") }
                } header: {
                    Text("Not Saved Yet")
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: isNameFocused) { if !isNameFocused { save() } }
        .onChange(of: isNotesFocused) { if !isNotesFocused { save() } }
        .onChange(of: edit.draft.phase) { save() }
        .onChange(of: edit.draft.loadRole) { save() }
        .onChange(of: edit.draft.lengthInDays) { save() }
        // A name still being typed when something else is clicked.
        .onDisappear { save() }
    }

    /// "Race" is no longer given to a cycle: only offered to one that has it.
    private var roles: [MicroLoadRole] {
        MicroLoadRole.allCases.filter { $0 != .race || edit.base.loadRole == .race }
    }

    @ViewBuilder private var length: some View {
        if let range = edit.lengthRange {
            Stepper(value: $edit.draft.lengthInDays, in: range) {
                LabeledContent("Length", value: days(edit.draft.lengthInDays))
            }
            Text("Days are taken from, or given to, the next micro-cycle. Planned workouts keep their days.")
                .appFont(.caption)
                .foregroundStyle(.secondary)
        } else {
            LabeledContent("Length", value: days(edit.draft.lengthInDays))
            if edit.base.level == .micro {
                Text("No micro-cycle starts the day after this one, so its length stays.")
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func days(_ count: Int) -> String {
        count == 1 ? "1 day" : "\(count) days"
    }

    private func figures(_ totals: MonthCalendarViewModel.Totals) -> String {
        guard totals.count > 0 else { return "None" }
        let figures = MonthCalendarFormat.figures(
            duration: totals.duration, distanceMeters: totals.distanceMeters
        )
        return "\(totals.count) · \(figures)"
    }

    private func save() {
        Task { await viewModel.save(edit) }
    }
}
#endif
