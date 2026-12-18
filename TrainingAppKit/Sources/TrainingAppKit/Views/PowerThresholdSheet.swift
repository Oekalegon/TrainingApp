import SwiftUI
import TrainingCore

/// The sheet for recording a threshold power from a date (IOS-180). Saving on a day that already has an entry for the
/// same sport and power source replaces it.
struct PowerThresholdSheet: View {
    @State var draft: PowerThresholdDraft
    /// Saves the entry; returns whether it worked. The sheet closes only when it did.
    let onSave: (PowerThresholdDraft) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var isShowingSaveError = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Sport", selection: Binding(get: { draft.sport }, set: { draft.select(sport: $0) })) {
                        ForEach(PowerThresholdDraft.sports, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Picker("Power From", selection: $draft.powerSource) {
                        ForEach(PowerSource.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    DatePicker("Effective From", selection: $draft.effectiveDate, displayedComponents: .date)
                } footer: {
                    Text("Power from different devices isn't on one scale, so each sport and device has its own threshold.")
                }

                Section {
                    Stepper("Threshold: \(draft.watts) W", value: $draft.watts, in: PowerThresholdDraft.validWatts, step: 5)
                } footer: {
                    if let message = draft.validationMessage {
                        Text(message).foregroundStyle(.red)
                    } else {
                        Text(draft.sport == .cycling
                            ? "Functional threshold power (FTP): the most you can hold for about an hour."
                            : "Critical power: the most you can hold for about 30 to 60 minutes.")
                    }
                }
            }
            .navigationTitle("Threshold Power")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        // Taken before the first await, so a change while it saves can't alter what is reported.
                        let saving = draft
                        isSaving = true
                        Task {
                            let saved = await onSave(saving)
                            isSaving = false
                            if saved { dismiss() } else { isShowingSaveError = true }
                        }
                    }
                    .disabled(isSaving || draft.validationMessage != nil)
                }
            }
            .alert("Couldn't Save", isPresented: $isShowingSaveError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("The threshold power couldn't be saved. Try again.")
            }
        }
    }
}
