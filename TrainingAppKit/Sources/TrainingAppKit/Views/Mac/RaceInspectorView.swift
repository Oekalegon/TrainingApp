#if os(macOS)
import SwiftUI
import TrainingCore

/// The inspector on a race (MAC-105). Each change is saved when it is finished: a picker chosen, Return or
/// leaving a field.
struct RaceInspectorView: View {
    let viewModel: MonthCalendarViewModel
    let race: Race

    var body: some View {
        Group {
            if let edit = viewModel.raceEdit(id: race.id) {
                // A new form for a new editor: nothing of the old one's stays.
                RaceForm(viewModel: viewModel, edit: edit).id(ObjectIdentifier(edit))
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // Read again after a reload or a change: it may have changed on the iPhone, by a move or an undo.
        .task(id: ReadKey(race: race, revision: viewModel.revision)) { await viewModel.openRaceEditor(id: race.id) }
    }

    private struct ReadKey: Equatable {
        let race: Race
        let revision: Int
    }
}

private struct RaceForm: View {
    private enum Field {
        case name, distance, pace, lowerHeartRate, upperHeartRate, load
    }

    let viewModel: MonthCalendarViewModel
    @Bindable var edit: MonthCalendarViewModel.RaceEdit
    @FocusState private var focus: Field?
    @State private var courseImportError: String?
    @State private var isImportingCourse = false

    private var unit: String { RaceGoalText.distanceUnit(edit.draft.distanceSystem) }

    var body: some View {
        Form {
            Section {
                Label(edit.base.name, systemImage: "flag.checkered").appFont(.headline)
                Text(viewModel.timing(of: edit.base)).foregroundStyle(.secondary)
            }
            Section {
                TextField("Name", text: $edit.draft.name)
                    .focused($focus, equals: .name)
                DatePicker(
                    "Date", selection: $edit.draft.date,
                    // A past race keeps its day, or gets one still to come.
                    in: min(viewModel.calendar.startOfDay(for: .now), edit.base.date)..., displayedComponents: .date
                )
                Picker("Distance", selection: $edit.draft.distancePreset) {
                    ForEach(RaceDistancePreset.allCases) { Text($0.title).tag($0) }
                }
                if edit.draft.distancePreset == .custom {
                    TextField("Distance (\(unit))", text: $edit.draft.customDistanceText)
                        .focused($focus, equals: .distance)
                }
                Toggle("Trail race", isOn: $edit.draft.isTrail)
                Picker("Priority", selection: $edit.draft.priority) {
                    ForEach(RacePriority.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            Section("Race Day") {
                Picker("Target", selection: $edit.draft.targetKind) {
                    ForEach(targetKinds) { Text($0.title).tag($0) }
                }
                targetFields
                TextField("Expected Load (TRIMP)", text: $edit.draft.loadText, prompt: Text("Estimated"))
                    .focused($focus, equals: .load)
            }
            // IOS-159: the race's route, which its race-day workout shows with its elevation and map.
            Section {
                CoursePickerRow(
                    selection: $edit.draft.courseID, courses: viewModel.courses.courses, importError: $courseImportError,
                    isImporting: isImportingCourse,
                    onImport: { url in Task { await importCourse(from: url) } },
                    onCommit: { save() })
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
        // The date picker shows the athlete's days, as the calendar does.
        .environment(\.timeZone, viewModel.calendar.timeZone)
        .onSubmit { save() }
        .onChange(of: focus) { save() }
        // The fields without an end to their editing.
        .onChange(of: edit.draft.date) { save() }
        .onChange(of: edit.draft.priority) { save() }
        .onChange(of: edit.draft.isTrail) { save() }
        .onChange(of: edit.draft.distancePreset) { _, preset in
            // The distance so far, to change from.
            if preset == .custom && edit.draft.customDistanceText.isEmpty {
                let units = edit.base.distanceMeters / RaceGoalText.metersPerUnit(edit.draft.distanceSystem)
                edit.draft.customDistanceText = RaceGoalText.text(of: units)
            }
            save()
        }
        .onChange(of: edit.draft.targetKind) { save() }
        .onChange(of: edit.draft.effort) { save() }
        .task { if viewModel.newItemID == edit.id { focus = .name } }
        // A field still being typed in when something else is clicked.
        .onDisappear { save() }
    }

    /// "Predicted from fitness" has nothing to predict it yet: only offered to a race that has it.
    private var targetKinds: [RaceDraft.TargetKind] {
        RaceDraft.TargetKind.allCases.filter { $0 != .predicted || edit.base.specificPhaseTarget == .predictedFromFitness }
    }

    @ViewBuilder private var targetFields: some View {
        switch edit.draft.targetKind {
        case .none, .predicted:
            EmptyView()
        case .pace:
            TextField("Pace (min/\(unit))", text: $edit.draft.paceText, prompt: Text("4:30"))
                .focused($focus, equals: .pace)
        case .heartRate:
            TextField("Heart Rate (bpm)", text: $edit.draft.lowerHeartRateText, prompt: Text("155"))
                .focused($focus, equals: .lowerHeartRate)
            TextField("Up to (bpm)", text: $edit.draft.upperHeartRateText, prompt: Text("Optional"))
                .focused($focus, equals: .upperHeartRate)
        case .effort:
            Picker("Effort (1 to 10)", selection: $edit.draft.effort) {
                ForEach(Array(SpecificPhaseTarget.perceivedEffortRange), id: \.self) { Text("\($0)").tag($0) }
            }
        }
    }

    private func save() {
        Task { await viewModel.save(edit) }
    }

    /// Adds the course of the GPX file and gives it to the race; the row's alert says why not.
    private func importCourse(from url: URL) async {
        guard !isImportingCourse else { return }
        isImportingCourse = true
        defer { isImportingCourse = false }
        do {
            edit.draft.courseID = try await CoursesViewModel.importCourse(from: url, into: viewModel.model, asOf: .now).id
            save()
        } catch {
            courseImportError = CoursesViewModel.importErrorText(error)
        }
    }
}
#endif
