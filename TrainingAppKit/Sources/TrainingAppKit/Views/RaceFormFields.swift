import SwiftUI
import TrainingCore

/// The name/date/priority `Form` fields for adding a race (MVP2-17) — embedded by `AddEntrySheet`
/// below its planned-workout/race type picker and by `AddRaceSheet`. The iPhone edits no existing race
/// yet (`RaceSheetViewModel` only creates new ones); the Mac does, in its inspector (MAC-105).
/// Its fields, and a second `Section` for the course (IOS-158).
struct RaceFormFields: View {
    @Bindable var viewModel: RaceSheetViewModel

    var body: some View {
        Section {
            TextField("Name", text: $viewModel.name)
            // Lower-bounded so this can't be used to route around the same past-date rule
            // `MicroCycleViewModel.addEntryDate(asOf:)` keeps at the entry point — see
            // `PlannedWorkoutSheetViewModel.minimumDate(asOf:)`'s own doc comment.
            DatePicker("Date", selection: $viewModel.date, in: viewModel.minimumDate()..., displayedComponents: .date)
            Picker("Distance", selection: $viewModel.distancePreset) {
                ForEach(RaceDistancePreset.allCases) { Text($0.title).tag($0) }
            }
            if viewModel.distancePreset == .custom {
                HStack {
                    TextField("Distance", text: $viewModel.customDistanceText)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        #endif
                        .accessibilityLabel("Custom race distance")
                    Text(viewModel.distanceSystem == .metric ? "km" : "mi").foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            Toggle("Trail race", isOn: $viewModel.isTrail)
            Picker("Priority", selection: $viewModel.priority) {
                ForEach(RacePriority.allCases, id: \.self) { priority in
                    Text(priority.label).tag(priority)
                }
            }
        }
        // IOS-158: the race's route, which the race-day workout shows with its elevation and map.
        Section {
            CoursePickerRow(
                selection: $viewModel.courseID, courses: viewModel.courses, importError: $viewModel.courseImportError,
                isImporting: viewModel.isImportingCourse,
                onImport: { url in Task { await viewModel.importCourse(from: url) } })
        }
    }
}
