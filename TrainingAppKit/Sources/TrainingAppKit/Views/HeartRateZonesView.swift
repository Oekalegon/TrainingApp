import SwiftUI
import TrainingCore

/// Heart Rate Zones (MVP2-123, MVP2-132, design doc §2.3): the zone settings in effect (resting and
/// maximum heart rate, lactate threshold, method) and a table of each zone's bpm range, then the
/// history of settings with the date each took effect. The athlete adds settings from a date with the
/// toolbar button (or by tapping a history row to change that entry), and swipes a row to delete it.
/// Maximum Heart Rate shows its value on the title's own row and where it came from (MVP2-56) on a
/// second row.
///
/// While Apple Health is connected, a switch decides whether the resting heart rate follows it; with
/// it on, the resting heart rate can't be edited. The maximum is never changed for the athlete: an
/// age estimate that differs is offered with a button, to accept.
struct HeartRateZonesView: View {
    let viewModel: AthleteViewModel
    let microCycleViewModel: MicroCycleViewModel
    /// Whether Apple Health is connected, which shows the resting-heart-rate switch.
    let showsHealthKitSwitch: Bool
    /// The sheet being shown: a new entry or one from the history.
    @State private var editing: HeartRateSettingsDraft?
    @State private var isShowingError = false
    /// The entry a swipe asked to delete, until the athlete confirms.
    @State private var pendingDelete: HeartRateZoneSettings?

    var body: some View {
        List {
            if let settings = viewModel.currentHeartRateZoneSettings {
                // The resting heart rate and the switch that decides who owns it, together.
                Section {
                    LabeledContent("Resting Heart Rate", value: "\(Int(settings.restingHeartRateBPM.rounded())) bpm")
                    if showsHealthKitSwitch {
                        Toggle("Use Apple Health", isOn: Binding(
                            get: { viewModel.athlete.usesHealthKitRestingHeartRate },
                            set: { isOn in
                                Task {
                                    if await !microCycleViewModel.setUsesHealthKitRestingHeartRate(isOn) { isShowingError = true }
                                }
                            }
                        ))
                    }
                } footer: {
                    if showsHealthKitSwitch {
                        Text(viewModel.athlete.usesHealthKitRestingHeartRate
                            ? "Your resting heart rate follows Apple Health and can't be edited here."
                            : "Enter your own resting heart rate with the add button.")
                    }
                }

                Section {
                    LabeledContent {
                        Text("\(Int(settings.maxHeartRateBPM.rounded())) bpm")
                    } label: {
                        Text("Maximum Heart Rate")
                        // Where the value came from (MVP2-56): an age estimate is a guess, a
                        // workout-measured value is a floor on the real max.
                        if let source = viewModel.maxHeartRateSourceDescription {
                            Text(source)
                        }
                    }
                    if let lactateThreshold = settings.lactateThresholdHeartRateBPM {
                        LabeledContent {
                            Text("\(Int(lactateThreshold.rounded())) bpm")
                        } label: {
                            Text("Lactate Threshold")
                            if let source = viewModel.lactateThresholdSourceDescription {
                                Text(source)
                            }
                        }
                    }
                    Picker("Zone Method", selection: Binding(
                        get: { settings.zoneMethod },
                        set: { chooseMethod($0) }
                    )) {
                        ForEach(HeartRateSettingsSheet.methods, id: \.self) { method in
                            Text(method.displayName).tag(method)
                        }
                    }
                } footer: {
                    Text("A new zone method applies from today. Earlier activities keep the one they were scored with.")
                }

                if let estimate = viewModel.offeredMaxHeartRateEstimate() {
                    Section {
                        Button("Use Age Estimate (\(Int(estimate)) bpm)") {
                            var draft = HeartRateSettingsDraft(prefilling: settings, effectiveDate: .now)
                            draft.maxHeartRate = Int(estimate)
                            Task { await save(draft, source: .formula) }
                        }
                    } footer: {
                        Text("Your age suggests a different maximum heart rate. It's only used if you accept it.")
                    }
                }

                // Each zone's own bpm range under the settings above (MVP1-71): a reference table
                // derived from them rather than a setting of its own, with the same colored dot as
                // the activity detail sheet's zone list (MVP1-70).
                if !viewModel.heartRateZoneRanges.isEmpty {
                    Section("Zones") {
                        ForEach(viewModel.heartRateZoneRanges) { zoneRange in
                            LabeledContent {
                                Text(bpmRangeText(zoneRange.bpmRange))
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(zoneRange.zone.color)
                                        .frame(width: 8, height: 8)
                                        .accessibilityHidden(true)
                                    Text("Zone \(zoneRange.zone.rawValue)")
                                }
                            }
                        }
                    }
                }
            } else {
                Section {
                    Text("No heart-rate zone settings on record yet.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("History") {
                ForEach(viewModel.heartRateHistory, id: \.effectiveDate) { entry in
                    Button {
                        editing = HeartRateSettingsDraft(
                            prefilling: entry, effectiveDate: AthleteViewModel.editingDate(for: entry.effectiveDate)
                        )
                    } label: {
                        LabeledContent {
                            Text(valuesText(entry))
                        } label: {
                            Text(dateText(entry.effectiveDate))
                        }
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        if viewModel.heartRateHistory.count > 1 {
                            AskingDeleteButton { pendingDelete = entry }
                        }
                    }
                }
            }
        }
        .navigationTitle(MoreRoute.heartRateZones.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Settings", systemImage: "plus") {
                    editing = HeartRateSettingsDraft(
                        prefilling: viewModel.currentHeartRateZoneSettings, effectiveDate: .now
                    )
                }
            }
        }
        .sheet(item: Binding(
            get: { editing.map(EditingDraft.init) },
            set: { editing = $0?.draft }
        )) { item in
            HeartRateSettingsSheet(
                draft: item.draft,
                isRestingLocked: showsHealthKitSwitch && viewModel.athlete.usesHealthKitRestingHeartRate
            ) { draft in
                await microCycleViewModel.recordHeartRateSettings(draft.settings())
            }
        }
        .modifier(DeleteEntryConfirmation(pending: $pendingDelete) { entry in
            AthleteViewModel.deleteMessage(of: valuesText(entry), from: dateText(entry.effectiveDate))
        } delete: { entry in
            if await !microCycleViewModel.removeHeartRateSettings(on: entry.effectiveDate) { isShowingError = true }
        })
        .alert("Couldn't Save", isPresented: $isShowingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The change couldn't be saved. Try again.")
        }
    }

    /// A history entry's two heart rates, as its row and the question before deleting it show them.
    private func valuesText(_ entry: HeartRateZoneSettings) -> String {
        "Resting \(Int(entry.restingHeartRateBPM.rounded())) · Max \(Int(entry.maxHeartRateBPM.rounded()))"
    }

    /// The zone method picker's choice: recorded from today at once, unless it needs a lactate threshold
    /// the athlete hasn't entered, in which case the settings sheet opens to enter it first.
    private func chooseMethod(_ method: HeartRateZoneMethod) {
        guard let draft = viewModel.zoneMethodDraft(method) else { return }
        if draft.needsLactateThresholdReview {
            editing = draft
        } else {
            Task {
                if await !microCycleViewModel.recordHeartRateSettings(draft.settings()) { isShowingError = true }
            }
        }
    }

    /// Records an accepted age estimate, as formula-sourced.
    private func save(_ draft: HeartRateSettingsDraft, source: MaxHeartRateSource) async {
        var settings = draft.settings()
        settings.maxHeartRateSource = source
        if await !microCycleViewModel.recordHeartRateSettings(settings) { isShowingError = true }
    }

    /// "120–133 bpm" — whole-number bpm on both ends, matching the other bpm figures here.
    private func bpmRangeText(_ range: ClosedRange<Double>) -> String {
        "\(Int(range.lowerBound.rounded()))–\(Int(range.upperBound.rounded())) bpm"
    }

    private func dateText(_ date: Date) -> String {
        if date == .distantPast { return AthleteViewModel.sinceTheStart }
        return date.formatted(Date.FormatStyle(timeZone: viewModel.athlete.timeZone).day().month(.abbreviated).year())
    }

    /// Wraps a draft for `.sheet(item:)`, which needs an `Identifiable` item.
    private struct EditingDraft: Identifiable {
        let draft: HeartRateSettingsDraft
        var id: Date { draft.effectiveDate }
    }
}
