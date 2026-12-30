import SwiftUI
import TrainingCore

/// The Create Plan wizard (MVP5-146), a sheet opened from Plans' New Plan action. Six steps
/// (start date, races, training approach, availability, peak volume, review) driven by
/// ``CreatePlanViewModel``; Back and Next sit in the bottom bar and the sheet closes only when the plan has been
/// stored, as a draft or, from the review step, as the active plan, handing it to `onCreated`.
struct CreatePlanView: View {
    @State private var viewModel: CreatePlanViewModel
    /// Called with the stored draft just before the sheet closes.
    let onCreated: (TrainingPlan) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var newRace: NewRaceSheet?
    @State private var availabilityEditor: RunAvailabilityEditor

    /// A new-race sheet being shown; identifiable so the sheet can be presented by item.
    struct NewRaceSheet: Identifiable {
        let id = UUID()
        let viewModel: RaceSheetViewModel
    }

    init(viewModel: CreatePlanViewModel, onCreated: @escaping (TrainingPlan) -> Void) {
        _viewModel = State(initialValue: viewModel)
        self.onCreated = onCreated
        _availabilityEditor = State(initialValue: RunAvailabilityEditor(
            saved: { viewModel.preferences.runAvailability },
            save: { viewModel.setAvailability($0); return true }
        ))
    }

    private static var footerPlacement: ToolbarItemPlacement {
        #if os(iOS)
        .bottomBar
        #else
        .automatic
        #endif
    }

    var body: some View {
        NavigationStack {
            Group {
                switch viewModel.step {
                case .startDate: StartDateStep(viewModel: viewModel)
                case .races: RacesStep(viewModel: viewModel) { newRace = NewRaceSheet(viewModel: viewModel.newRaceViewModel()) }
                case .paradigm: ParadigmStep(viewModel: viewModel)
                case .preferences: PreferencesStep(viewModel: viewModel, editor: availabilityEditor)
                case .peakVolume: PeakVolumeStep(viewModel: viewModel)
                case .review: ReviewStep(viewModel: viewModel) { plan in onCreated(plan); dismiss() }
                }
            }
            .navigationTitle(viewModel.step.title)
            #if os(iOS)
            .contentMargins(.bottom, 72, for: .scrollContent)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                // The decimal pad has no return key and covers the bottom bar, so give it a way out.
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
                #endif
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Cancel")
                        .disabled(viewModel.isBusy)
                }
                ToolbarItem(placement: Self.footerPlacement) {
                    Button("Back") { viewModel.back() }
                        .disabled(!viewModel.canGoBack)
                }
                ToolbarItem(placement: .status) {
                    Text("Step \(viewModel.step.rawValue + 1) of \(CreatePlanStep.allCases.count)")
                        .appFont(.footnote).foregroundStyle(.secondary)
                }
                ToolbarItem(placement: Self.footerPlacement) {
                    if viewModel.step == .review {
                        Button("Create Draft") {
                            Task {
                                if let plan = await viewModel.commit() {
                                    onCreated(plan)
                                    dismiss()
                                }
                            }
                        }
                        .fontWeight(.semibold)
                        .disabled(viewModel.proposal == nil || viewModel.isBusy || viewModel.problem(in: .review) != nil)
                    } else {
                        Button("Next") { viewModel.next() }
                            .fontWeight(.semibold)
                            .disabled(!viewModel.canAdvance)
                    }
                }
            }
        }
        .interactiveDismissDisabled(viewModel.isBusy)
        .task { await viewModel.load() }
        .sheet(item: $newRace, onDismiss: nil) { sheet in
            AddRaceSheet(viewModel: sheet.viewModel)
                .onDisappear { Task { await viewModel.raceWasAdded(sheet.viewModel.lastSavedRace) } }
        }
    }
}

// MARK: - Steps

private struct StartDateStep: View {
    @Bindable var viewModel: CreatePlanViewModel

    var body: some View {
        Form {
            Section {
                DatePicker(
                    "Start date", selection: $viewModel.startDate, in: viewModel.earliestStart..., displayedComponents: .date
                )
                .datePickerStyle(.graphical)
            } footer: {
                Text("The first day of the plan. It runs from here to your target race.")
            }
            ProblemRow(text: viewModel.problem(in: .startDate))
        }
    }
}

private struct RacesStep: View {
    @Bindable var viewModel: CreatePlanViewModel
    let addRace: () -> Void

    var body: some View {
        Form {
            Section {
                if viewModel.upcomingRaces.isEmpty {
                    Text("You have no upcoming races yet. Add the race you are training for.")
                        .foregroundStyle(.secondary)
                }
                ForEach(viewModel.upcomingRaces) { race in
                    RaceRow(viewModel: viewModel, race: race)
                }
                Button("Add a New Race…", systemImage: "plus", action: addRace)
            } header: {
                Text("Upcoming Races")
            } footer: {
                Text("Tick the race the plan builds towards (primary) and any others on the way. A secondary race gets a short taper and recovery, a tertiary one counts as training. A priority chosen here applies to this plan only.")
            }
            if let error = viewModel.loadError { ProblemRow(text: error) }
            ProblemRow(text: viewModel.problem(in: .races))
        }
    }
}

private struct RaceRow: View {
    @Bindable var viewModel: CreatePlanViewModel
    let race: Race
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isSelected = viewModel.selectedRaceIDs.contains(race.id)
        let state = viewModel.windowState(of: race)
        let isBlocked = !isSelected && (state == .beforeStart || state == .afterTarget)
        VStack(alignment: .leading, spacing: 6) {
            Button { viewModel.toggle(race) } label: {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(race.name).foregroundStyle(.primary)
                        Text("\(race.date.formatted(date: .abbreviated, time: .omitted)) · \(WorkoutBlockCard.distanceText(race.distanceMeters, in: .deviceDefault))")
                            .appFont(.subheadline).foregroundStyle(.secondary)
                        Label(windowText(state), systemImage: windowSymbol(state))
                            .appFont(.footnote).foregroundStyle(state == .inWindow ? Color.secondary : Color.orange)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isBlocked)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(race.name), \(race.date.formatted(date: .long, time: .omitted)), \(windowText(state))")
            .accessibilityValue(isSelected ? "Selected" : "Not selected")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            if isSelected {
                Picker("Priority in this plan", selection: Binding(
                    get: { viewModel.priority(of: race) }, set: { viewModel.setPriority($0, of: race) }
                )) {
                    ForEach(RacePriority.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }
    }

    private func windowText(_ state: RaceWindowState) -> String {
        switch state {
        case .inWindow: "In the plan"
        case .beforeStart: "Before the start date"
        case .afterTarget: "After the target race, not in the plan"
        case .noTarget: "Not in the plan until a primary race is chosen"
        }
    }

    private func windowSymbol(_ state: RaceWindowState) -> String {
        state == .inWindow ? "calendar.badge.checkmark" : "calendar.badge.exclamationmark"
    }
}

private struct ParadigmStep: View {
    @Bindable var viewModel: CreatePlanViewModel

    var body: some View {
        Form {
            Section {
                ForEach(viewModel.paradigms, id: \.name) { paradigm in
                    Button {
                        viewModel.paradigm = paradigm
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(paradigm.name).foregroundStyle(.primary)
                                Text(Self.blurb(for: paradigm)).appFont(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if viewModel.paradigm.name == paradigm.name {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor).accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(viewModel.paradigm.name == paradigm.name ? .isSelected : [])
                }
            } header: {
                Text("Approach")
            }
            if let warning = viewModel.calibrationWarning {
                Section {
                    Label {
                        Text("The \(viewModel.paradigm.name) percentages are calibrated for a marathon (\(WorkoutBlockCard.distanceText(warning.calibratedDistanceMeters, in: .deviceDefault))). Your target race is \(WorkoutBlockCard.distanceText(warning.raceDistanceMeters, in: .deviceDefault)), so the paces will be less accurate.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    .appFont(.subheadline)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Warning. The approach is calibrated for a marathon, your race is a different distance.")
                }
            }
            Section {
                Picker("Micro-cycle length", selection: $viewModel.microLength) {
                    ForEach(CreatePlanViewModel.microLengths, id: \.self) { Text("\($0) days").tag($0) }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Micro-cycle")
            } footer: {
                Text("The length of one training cycle, usually a week. The triphasic structural and specific phases are 6 weeks, so 10-day micro-cycles round them to 4.")
            }
            Section {
                Picker("Meso-cycle pattern", selection: $viewModel.mesoPattern) {
                    ForEach(CreatePlanViewModel.mesoPatterns, id: \.self) { pattern in
                        Text(pattern.name).accessibilityLabel(CreatePlanViewModel.spokenName(of: pattern)).tag(pattern)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Meso-cycle")
            } footer: {
                Text("Build micro-cycles followed by a recovery one: 2:1 recovers after at most two, 3:1 after at most three. Each phase is split to fit, so some meso-cycles are shorter. The taper is not split.")
            }
        }
    }

    static func blurb(for paradigm: TrainingParadigm) -> String {
        if paradigm.phases.contains(.structural) {
            "Triphasic (Run Elite): base, structural and specific phases with sprints and race-pace work."
        } else {
            "About 80% easy and 20% hard running, in base, build, peak and taper phases."
        }
    }
}

private struct PreferencesStep: View {
    @Bindable var viewModel: CreatePlanViewModel
    let editor: RunAvailabilityEditor

    var body: some View {
        Form {
            Section {
                ForEach(viewModel.weekdays, id: \.self) { weekday in
                    NavigationLink {
                        RunAvailabilityDayView(editor: editor, weekday: weekday)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(weekday.displayName)
                            Text(editor.shown.summary(on: weekday)).appFont(.subheadline).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if viewModel.hasAvailabilityOverride {
                    Button("Use My Athlete Settings Again", systemImage: "arrow.uturn.backward") { viewModel.resetAvailability() }
                }
            } header: {
                Text("Running Availability")
            } footer: {
                Text(viewModel.hasAvailabilityOverride
                    ? "Changed for this plan only. Your Athlete settings are not touched."
                    : "Taken from your Athlete settings. Changes here apply to this plan only.")
            }
            if viewModel.offersConditioning {
                Section {
                    Toggle("Start with a conditioning phase", isOn: $viewModel.preferences.includeConditioning)
                } footer: {
                    Text("For returning from illness or injury: easy running only, ramping up gently before base. It is left out when there isn't time for it.")
                }
            }
            Section {
                Toggle("Limit runs per week", isOn: Binding(
                    get: { viewModel.runsPerWeek != nil },
                    set: { viewModel.runsPerWeek = $0 ? min(4, viewModel.maxRunsPerWeek) : nil }
                ))
                if let runs = viewModel.runsPerWeek {
                    Stepper(
                        "\(runs) \(runs == 1 ? "run" : "runs") a week",
                        value: Binding(get: { runs }, set: { viewModel.runsPerWeek = $0 }),
                        in: 1...viewModel.maxRunsPerWeek
                    )
                }
            } footer: {
                Text("The plan picks the days of the easy runs that are spaced best. Hard sessions and long runs are never dropped for it.")
            }
            if viewModel.offersSpecialBlocks {
                Section {
                    Stepper(
                        viewModel.specialBlocks == 0
                            ? "No special blocks"
                            : "\(viewModel.specialBlocks) special \(viewModel.specialBlocks == 1 ? "block" : "blocks")",
                        value: Binding(
                            get: { viewModel.specialBlocks },
                            set: { viewModel.specialBlocks = $0 }
                        ),
                        in: 0...2
                    )
                } footer: {
                    Text(viewModel.targetIsUltra
                        ? "A special block is a long run on two consecutive days, late in the specific phase. Fewer are placed when they don't fit."
                        : "A special block is a micro-cycle with two sessions in one day, late in the specific phase. Fewer are placed when they don't fit.")
                }
            }
            Section {
                Toggle("Include performance tests", isOn: $viewModel.includesTests)
                if viewModel.includesTests {
                    Toggle("Start with a max heart rate test", isOn: $viewModel.includesMaxHeartRateTest)
                }
            } header: {
                Text("Performance Tests")
            } footer: {
                if viewModel.includesTests, let text = viewModel.testsDescription {
                    Text("\(text) A test takes the place of a session.")
                } else {
                    Text("Tests show your progress during the plan, with the race as the last one.")
                }
            }
            ProblemRow(text: viewModel.problem(in: .preferences))
        }
    }
}

private struct PeakVolumeStep: View {
    @Bindable var viewModel: CreatePlanViewModel

    var body: some View {
        Form {
            PeakVolumeSection(
                draft: $viewModel.peak, measures: [.duration, .distance],
                footer: "The most you want to reach in one week of 7 days. A 10- or 14-day micro-cycle is scaled to it."
            )
            StartingVolumeSection(draft: $viewModel.startVolume)
            ProblemRow(text: viewModel.volumeStepProblem)
        }
    }
}

private struct ReviewStep: View {
    @Bindable var viewModel: CreatePlanViewModel
    /// Called with the plan once it is stored as the active plan.
    let onActivated: (TrainingPlan) -> Void

    var body: some View {
        Form {
            Section {
                TextField(viewModel.reviewName.isEmpty ? "Name" : viewModel.reviewName, text: $viewModel.name)
                    .accessibilityLabel("Plan name")
            } header: {
                Text("Name")
            }
            Section("Your Choices") {
                LabeledContent("Starts", value: viewModel.startDate.formatted(date: .abbreviated, time: .omitted))
                if let target = viewModel.targetRace {
                    LabeledContent("Target race", value: "\(target.name), \(target.date.formatted(date: .abbreviated, time: .omitted))")
                }
                let others = viewModel.includedRaces.filter { $0.id != viewModel.targetRace?.id }
                if !others.isEmpty {
                    LabeledContent("Other races", value: others.map(\.name).joined(separator: ", "))
                }
                LabeledContent("Approach", value: viewModel.paradigm.name)
                LabeledContent("Micro-cycle", value: "\(viewModel.microLength) days")
                LabeledContent("Meso-cycle", value: viewModel.mesoPattern.name)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Meso-cycle, \(CreatePlanViewModel.spokenName(of: viewModel.mesoPattern))")
                if let runs = viewModel.runsPerWeek { LabeledContent("Runs a week", value: "\(runs)") }
                if viewModel.specialBlocks > 0 { LabeledContent("Special blocks", value: "\(viewModel.specialBlocks)") }
                LabeledContent("Performance tests", value: viewModel.includesTests
                    ? (viewModel.includesMaxHeartRateTest ? "Yes, with max heart rate" : "Yes") : "No")
            }
            Section {
                Button {
                    Task { await viewModel.generate() }
                } label: {
                    HStack {
                        Text(viewModel.proposal == nil ? "Generate Plan" : "Generate Again")
                        if viewModel.isGenerating { Spacer(); ProgressView() }
                    }
                }
                .disabled(viewModel.isBusy || !viewModel.isReadyToGenerate)
                if let failure = viewModel.failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .appFont(.subheadline).foregroundStyle(.red)
                        .accessibilityLabel("Error. \(failure)")
                }
            } footer: {
                Text("Create Draft saves the plan under More ▸ Plans and changes nothing in your calendar. Below the preview you can activate it instead.")
            }
            if let summary = viewModel.summary { SummarySections(summary: summary) }
            PlanPreviewSections(viewModel: viewModel, onActivated: onActivated)
            ProblemRow(text: viewModel.problem(in: .review))
        }
    }
}

private struct SummarySections: View {
    let summary: PlanProposalSummary

    var body: some View {
        Section("Layout") {
            if let dates = summary.dates {
                LabeledContent("Runs", value: "\(dates.lowerBound.formatted(date: .abbreviated, time: .omitted)) to \(dates.upperBound.formatted(date: .abbreviated, time: .omitted))")
            }
            LabeledContent("Micro-cycles", value: "\(summary.microCount) × \(summary.microLengthDays) days")
            LabeledContent("Planned workouts", value: "\(summary.workoutCount)")
            ForEach(summary.phases) { phase in
                LabeledContent(phase.name, value: "\(phase.microCount) micro-cycle\(phase.microCount == 1 ? "" : "s")")
            }
        }
        if let note = summary.calibrationNote {
            Section { Label(note, systemImage: "exclamationmark.triangle.fill").appFont(.subheadline).foregroundStyle(.orange) }
        }
        if !summary.compromises.isEmpty {
            Section("Compromises") {
                ForEach(summary.compromises, id: \.self) { Text($0).appFont(.subheadline) }
            }
        }
        if !summary.risks.isEmpty {
            Section("Risks") {
                ForEach(summary.risks, id: \.self) { Label($0, systemImage: "exclamationmark.octagon.fill").appFont(.subheadline).foregroundStyle(.red) }
            }
        }
        if !summary.warnings.isEmpty {
            Section("Warnings") {
                ForEach(summary.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").appFont(.subheadline).foregroundStyle(.orange) }
            }
        }
        if summary.compromises.isEmpty, summary.risks.isEmpty, summary.warnings.isEmpty {
            Section { Label("The guardrails found nothing to flag.", systemImage: "checkmark.circle").appFont(.subheadline) }
        }
    }
}

/// A step's problem as a red row; nothing when there is none.
private struct ProblemRow: View {
    let text: String?

    var body: some View {
        if let text {
            Section {
                Label(text, systemImage: "exclamationmark.circle")
                    .appFont(.subheadline).foregroundStyle(.red)
                    .accessibilityLabel("Needs attention. \(text)")
            }
        }
    }
}
