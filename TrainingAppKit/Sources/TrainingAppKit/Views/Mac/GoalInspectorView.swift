#if os(macOS)
import SwiftUI
import TrainingCore

/// The inspector on a goal (MAC-105), saving each change as it is finished, like the race's.
struct GoalInspectorView: View {
    let viewModel: MonthCalendarViewModel
    let goal: Goal

    var body: some View {
        Group {
            if let edit = viewModel.goalEdit(id: goal.id) {
                GoalForm(viewModel: viewModel, edit: edit).id(ObjectIdentifier(edit))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: ReadKey(goal: goal, revision: viewModel.revision)) { await viewModel.openGoalEditor(id: goal.id) }
    }

    private struct ReadKey: Equatable {
        let goal: Goal
        let revision: Int
    }
}

private struct GoalForm: View {
    private enum Field {
        case name, distance, time, amount, notes
    }

    let viewModel: MonthCalendarViewModel
    @Bindable var edit: MonthCalendarViewModel.GoalEdit
    @FocusState private var focus: Field?

    var body: some View {
        Form {
            Section {
                Label(edit.base.name, systemImage: "target").appFont(.headline)
            }
            Section {
                TextField("Name", text: $edit.draft.name)
                    .focused($focus, equals: .name)
                Picker("Goal", selection: $edit.draft.kind) {
                    ForEach(GoalDraft.Kind.allCases) { Text($0.title).tag($0) }
                }
                targetFields
            }
            Section("Notes") {
                TextField("Notes", text: $edit.draft.notes, axis: .vertical)
                    .labelsHidden()
                    .lineLimit(4...12)
                    .focused($focus, equals: .notes)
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
        .onSubmit { save() }
        .onChange(of: focus) { save() }
        .onChange(of: edit.draft.kind) { save() }
        .onChange(of: edit.draft.timeSport) { save() }
        .onChange(of: edit.draft.volumeSport) { save() }
        .onChange(of: edit.draft.measure) {
            // Kilometres typed aren't hours.
            edit.draft.amountText = ""
            save()
        }
        .onChange(of: edit.draft.period) { save() }
        .task { if viewModel.newItemID == edit.id { focus = .name } }
        .onDisappear { save() }
    }

    @ViewBuilder private var targetFields: some View {
        switch edit.draft.kind {
        case .freeText:
            EmptyView()
        case .time:
            Picker("Sport", selection: $edit.draft.timeSport) {
                ForEach(sports(including: edit.draft.timeSport), id: \.self) { Text($0.displayName).tag($0) }
            }
            TextField("Distance (\(RaceGoalText.distanceUnit(edit.draft.distanceSystem)))", text: $edit.draft.distanceText)
                .focused($focus, equals: .distance)
            TextField("Time or Faster", text: $edit.draft.timeText, prompt: Text("19:59"))
                .focused($focus, equals: .time)
        case .volume:
            Picker("Sport", selection: $edit.draft.volumeSport) {
                Text("All Sports").tag(Sport?.none)
                ForEach(sports(including: edit.draft.volumeSport), id: \.self) { Text($0.displayName).tag(Sport?.some($0)) }
            }
            Picker("Counting", selection: $edit.draft.measure) {
                Text("Distance").tag(GoalMeasure.distanceMeters)
                Text("Time").tag(GoalMeasure.durationSeconds)
            }
            TextField("Amount (\(edit.draft.amountUnit))", text: $edit.draft.amountText)
                .focused($focus, equals: .amount)
            Picker("Per", selection: $edit.draft.period) {
                ForEach(GoalPeriod.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
    }

    /// The usual sports, and the goal's own when it is another one.
    private func sports(including sport: Sport?) -> [Sport] {
        guard let sport, !Sport.selectable.contains(sport) else { return Sport.selectable }
        return Sport.selectable + [sport]
    }

    private func save() {
        Task { await viewModel.save(edit) }
    }
}
#endif
