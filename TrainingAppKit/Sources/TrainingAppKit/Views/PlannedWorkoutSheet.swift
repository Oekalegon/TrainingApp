import SwiftUI
import TrainingCore

/// A short label for a guardrail finding's ``PlanRule`` — `TrainingCore` has no opinion on display
/// strings, same reasoning as `Sport+Display.swift`.
extension PlanRule {
    var displayName: String {
        switch self {
        case .tsbBand: "Form (TSB) out of range"
        case .monotony: "Monotony"
        case .strain: "Strain"
        case .raceDayTSB: "Form on race day"
        case .longestRun: "Longest run"
        case .intensityDistribution: "Intensity distribution"
        case .hardSessionSpacing: "Hard session spacing"
        case .hardSessionsPerMicro: "Hard sessions per micro"
        case .weekdayPreference: "Running days"
        }
    }
}

extension Severity {
    var tintColor: Color {
        switch self {
        case .info: .secondary
        case .warning: .orange
        case .risk: .red
        }
    }
}

/// The "Create Planned Workout" sheet (MVP2-15, design doc): pick a `WorkoutTemplate`, adjust its
/// parameters with a live expected-load preview, see non-blocking guardrail warnings for the
/// hypothetical addition, then save. Own `NavigationStack`/no explicit close button, matching
/// `MicroCycleView`'s `.sheet(item: $selectedActivity)` convention.
struct PlannedWorkoutSheet: View {
    @Bindable var viewModel: PlannedWorkoutSheetViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var isShowingSaveError = false

    var body: some View {
        NavigationStack {
            Form {
                PlannedWorkoutFormFields(viewModel: viewModel)
            }
            .navigationTitle("Planned Workout")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                // Symbol-only, matching Apple Health's own sheet toolbars, rather than "Cancel"/
                // "Save" text buttons.
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task {
                            if await viewModel.save() {
                                dismiss()
                            } else {
                                isShowingSaveError = true
                            }
                        }
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .accessibilityLabel("Save")
                    .disabled(!viewModel.canSave || viewModel.isSaving)
                }
            }
            .alert("Couldn't Save Workout", isPresented: $isShowingSaveError, presenting: viewModel.saveError) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
        }
    }
}

extension EnvironmentValues {
    /// Called when a change in ``PlannedWorkoutFormFields`` is finished (a slider let go, a name entered, a
    /// workout picked), for a form that saves as it goes: the Mac's inspector (MAC-104). `nil` for the
    /// sheets, which have a save button.
    @Entry var planFieldsCommit: (@MainActor () -> Void)? = nil
}

/// The template/parameters/expected-load/guardrail `Form` sections `PlannedWorkoutSheet` shows —
/// pulled out so `AddEntrySheet` (MVP2-22) can embed the same fields below its planned-workout/
/// race type picker, inside its own `Form`/toolbar/save flow, without duplicating this content.
/// `PlannedWorkoutSheet` itself (used standalone for MVP2-39's edit mode, which has no type
/// picker) still owns the `Form`, title, toolbar, and save-error alert around this.
struct PlannedWorkoutFormFields: View {
    @Bindable var viewModel: PlannedWorkoutSheetViewModel
    /// The ranked list of workouts for the day while its sheet is open (MVP5-156). Made when a button is tapped and kept
    /// here, so the sheet's content isn't rebuilt (and its ranking started again) each time this view's body is evaluated.
    @State private var suggestions: WorkoutSuggestionsViewModel?
    @Environment(\.planFieldsCommit) private var commit
    /// In the Mac's workout info panel (MAC-112) a plan isn't replaced (it is deleted and a new one added), and its
    /// course is a row of the Workout section.
    @Environment(\.isInWorkoutInfoPanel) private var isInWorkoutInfoPanel
    @FocusState private var isNameFocused: Bool
    @FocusState private var isNotesFocused: Bool

    fileprivate static let loadFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
    fileprivate static let dayRangeFormat = Date.FormatStyle.dateTime.month(.abbreviated).day()

    /// The sheet with the ranked workouts. It goes on the button that opens it, never on the `Section`: a modifier on a
    /// section is applied to every row, and several rows presenting one sheet closed the iPhone's add sheet instead.
    private var suggestionsSheet: SuggestionsSheet {
        SuggestionsSheet(suggestions: $suggestions) {
            viewModel.choose($0)
            commit?()
        }
    }

    /// The venue (MVP2-151): a picker when the template leaves it open, a read-only row when it fixes
    /// it, nothing for a sport without venues. The sport is the template's, shown read-only.
    @ViewBuilder
    private var venueRow: some View {
        if let sport = viewModel.sport {
            LabeledContent("Sport", value: sport.displayName)
        }
        if viewModel.offersVenueChoice {
            Picker("Venue", selection: $viewModel.venue) {
                if viewModel.venue == nil { Text("Not Set").tag(nil as Venue?) }
                ForEach(viewModel.venueOptions, id: \.self) { venue in
                    Text(venue.displayName).tag(venue as Venue?)
                }
            }
        } else if let venue = viewModel.venue {
            LabeledContent("Venue", value: venue.displayName)
        }
    }

    /// IOS-158: the route it is run on, for its elevation and map.
    private var courseRow: some View {
        Group {
            CoursePickerRow(
                selection: Binding(
                    get: { viewModel.courseID },
                    set: { id in Task { if await viewModel.chooseCourse(id) { commit?() } } }),
                courses: viewModel.courses, importError: $viewModel.courseImportError, errorTitle: "Couldn't Set Course",
                inherited: viewModel.inheritedCourse, isImporting: viewModel.isImportingCourse,
                onImport: { url in Task { if await viewModel.importCourse(from: url) { commit?() } } },
                isCompact: isInWorkoutInfoPanel)
            if viewModel.showsTestSegment {
                TestSegmentRow(
                    model: viewModel.trainingModel, selection: viewModel.testSegmentID,
                    courseID: viewModel.effectiveCourseID, inheritedID: viewModel.inheritedTestSegmentID, canInherit: true
                ) { id in
                    viewModel.chooseTestSegment(id)
                    commit?()
                }
            }
        }
    }

    var body: some View {
        // "Workout" in both modes: the section holds Name/Date (and, in create mode, the
        // template picker) throughout -- it isn't just about picking a template, which "Template"
        // used to say back when that field was the whole section (MVP2-15), before Name/Date
        // joined it.
        Section("Workout") {
            if viewModel.isEditing {
                // Editable (MVP2-110): saving a new name makes a new workout rather than renaming
                // one that other plans may share (MVP2-39).
                if viewModel.editedWorkoutName != nil {
                    TextField("Name", text: $viewModel.workoutName)
                        .focused($isNameFocused)
                        .onSubmit { commit?() }
                        .onChange(of: isNameFocused) { if !isNameFocused { commit?() } }
                } else {
                    LabeledContent("Name", value: "Planned workout")
                }
                if viewModel.editedWorkoutName != nil, !viewModel.canEditParameters {
                    Text(viewModel.templateIsMissing
                        ? "This workout's parameters can't be changed — the template it was made from no longer exists."
                        : "This workout's parameters can't be changed — it wasn't created from a template.")
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                }
                if viewModel.canReplaceWorkout, !isInWorkoutInfoPanel {
                    Button("Replace Workout…", systemImage: "arrow.triangle.2.circlepath") { suggestions = viewModel.makeSuggestions() }
                        .modifier(suggestionsSheet)
                }
            } else {
                Button("Find the Best Workout…", systemImage: "list.number") { suggestions = viewModel.makeSuggestions() }
                    .modifier(suggestionsSheet)
                // By sport, kind and folder, as in the library (MVP2-162).
                TemplatePickerMenu(selection: $viewModel.selectedTemplate, templates: viewModel.templates)
                TextField("Name", text: $viewModel.workoutName)
            }
            venueRow
            // Lower-bounded so this can't be used to route around the same past-date rule
            // `MicroCycleViewModel.addEntryDate(asOf:)` keeps at the entry point -- without this, a
            // sheet opened for today could still be scrolled back to yesterday from here.
            DatePicker("Date", selection: $viewModel.date, in: viewModel.minimumDate()..., displayedComponents: .date)
            if isInWorkoutInfoPanel { courseRow }
        }

        if !isInWorkoutInfoPanel {
            Section { courseRow }
        }

        // What the steps can't say, for this day only (KIT-37). Return is a new line, so a change is finished when the
        // field loses focus.
        Section("Notes") {
            TextField("Notes", text: $viewModel.notes, prompt: Text("Instructions for the day"), axis: .vertical)
                .labelsHidden()
                .lineLimit(2...8)
                .focused($isNotesFocused)
                .onChange(of: isNotesFocused) { if !isNotesFocused { commit?() } }
        }

        if viewModel.isEditing, !viewModel.editableParameters.isEmpty {
            Section("Parameters") {
                ForEach(viewModel.editableParameters) { parameter in
                    ParameterRow(
                        parameter: parameter, values: viewModel.sliderValues(of: parameter),
                        value: Binding(
                            get: { viewModel.parameterValues[parameter.key] ?? parameter.defaultValue },
                            set: { viewModel.setParameterValue($0, forKey: parameter.key) }
                        )
                    )
                }
            }
        }

        if viewModel.isEditing {
            Section("Expected Load") {
                if let expectedLoad = viewModel.expectedLoad {
                    HStack {
                        Image(systemName: TrainingMetricKind.load.icon)
                        let text = "\(expectedLoad.value.formatted(Self.loadFormat)) TRIMP"
                        Text(text)
                            // An estimate unless the athlete set the load (MVP2-8).
                            .accessibilityLabel(EstimateMarker.spoken(text, isEstimated: viewModel.isExpectedLoadEstimated))
                    }
                }
                Toggle("Override estimate", isOn: Binding(
                    get: { viewModel.loadOverride != nil },
                    set: { viewModel.loadOverride = $0 ? (viewModel.expectedLoad?.value.rounded() ?? 0) : nil }
                ))
                if viewModel.loadOverride != nil {
                    TextField("TRIMP", value: $viewModel.loadOverride, format: .number.precision(.fractionLength(0)))
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                }
            }
        }

        if let selectedTemplate = viewModel.selectedTemplate {
            if !selectedTemplate.parameters.isEmpty {
                Section("Parameters") {
                    ForEach(selectedTemplate.parameters) { parameter in
                        ParameterRow(
                            parameter: parameter, values: viewModel.sliderValues(of: parameter),
                            value: Binding(
                                get: { viewModel.parameterValues[parameter.key] ?? parameter.defaultValue },
                                set: { viewModel.setParameterValue($0, forKey: parameter.key) }
                            )
                        )
                    }
                }
            }

            Section("Expected Load") {
                if let expectedLoad = viewModel.expectedLoad {
                    HStack {
                        Image(systemName: TrainingMetricKind.load.icon)
                        let text = "\(expectedLoad.value.formatted(Self.loadFormat)) TRIMP"
                        Text(text)
                            // An estimate unless the athlete set the load (MVP2-8).
                            .accessibilityLabel(EstimateMarker.spoken(text, isEstimated: viewModel.isExpectedLoadEstimated))
                    }
                } else {
                    Text("Not available")
                        .foregroundStyle(.secondary)
                }
            }
        }

        // Shown in both modes (in edit mode there's no selected template, only the edited
        // plan's own projection).
        if viewModel.isEditing || viewModel.selectedTemplate != nil {
            let guardrailSummaries = viewModel.guardrailSummaries
            if !guardrailSummaries.isEmpty {
                Section("Guardrail Warnings") {
                    ForEach(guardrailSummaries) { summary in
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(summary.message ?? summary.rule.displayName)
                                if summary.dayCount > 1 {
                                    Text("\(summary.firstDay.formatted(Self.dayRangeFormat)) – \(summary.lastDay.formatted(Self.dayRangeFormat)) · \(summary.dayCount) days")
                                        .appFont(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(summary.firstDay.formatted(Self.dayRangeFormat))
                                        .appFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                        .foregroundStyle(summary.severity.tintColor)
                    }
                }
            }

            if let guardrailDiagnostic = viewModel.guardrailDiagnostic {
                Section {
                    DisclosureGroup("Projected CTL/ATL/TSB/ratio by day") {
                        Text(guardrailDiagnostic)
                            .appFont(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// Presents ``WorkoutSuggestionsView`` while `suggestions` is set (MVP5-156).
private struct SuggestionsSheet: ViewModifier {
    @Binding var suggestions: WorkoutSuggestionsViewModel?
    let choose: (RankedWorkout) -> Void

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding(get: { suggestions != nil }, set: { if !$0 { suggestions = nil } })) {
            if let suggestions {
                WorkoutSuggestionsView(viewModel: suggestions, onPick: choose)
                    #if os(macOS)
                    // A sheet on the Mac takes its content's size, and a list has none of its own.
                    .frame(width: 520, height: 600)
                    #endif
            }
        }
    }
}

/// One template parameter's label plus a slider bound to its current value, formatted per `ParameterUnit`. The slider
/// moves from one of `values` to the next (MVP2-163): the steps grow with the value, so it runs over their positions.
private struct ParameterRow: View {
    let parameter: WorkoutTemplateParameter
    /// The values offered, ascending (``PlannedWorkoutSheetViewModel/sliderValues(of:)``).
    let values: [Double]
    @Binding var value: Double
    @Environment(\.planFieldsCommit) private var commit
    @State private var isDragging = false

    /// The position of the value among `values` (the nearest one, for a value between two), and writing a position writes its
    /// value.
    private var position: Binding<Double> {
        Binding(
            get: {
                let index = values.indices.min { abs(values[$0] - value) < abs(values[$1] - value) } ?? 0
                return Double(index)
            },
            set: { position in
                guard !values.isEmpty else { return }
                let index = min(max(Int(position.rounded()), 0), values.count - 1)
                if values[index] != value { value = values[index] }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(parameter.name)
                Spacer()
                Text(parameter.formatted(value))
                    .foregroundStyle(.secondary)
            }
            Slider(value: position, in: 0...Double(max(values.count - 1, 1)), step: 1) { editing in
                isDragging = editing
                if !editing { commit?() }
            }
                // Changed without a drag: with the keyboard or VoiceOver.
                .onChange(of: value) { if !isDragging { commit?() } }
                .accessibilityLabel(parameter.name)
                .accessibilityValue(parameter.formatted(value))
        }
    }
}
