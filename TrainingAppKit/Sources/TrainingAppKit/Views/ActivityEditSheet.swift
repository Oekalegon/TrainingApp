import SwiftUI
import TrainingCore

/// The Edit screen of an activity (IOS-119), opened from its ⋯ menu: title, sport and venue, how hard it felt and
/// notes.
struct ActivityEditSheet: View {
    @State var edit: ActivityEdit
    /// What the activity is called without a name of its own, shown in the empty title field.
    let defaultTitle: String
    /// Saves the edit; `false` keeps the sheet open with a message.
    let onSave: (ActivityEdit) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var isShowingSaveError = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField(defaultTitle, text: $edit.title)
                        .accessibilityLabel("Title")
                }
                Section {
                    Picker("Sport", selection: Binding(get: { edit.sport }, set: { edit.select($0) })) {
                        ForEach(sportOptions, id: \.self) { sport in
                            Text(sport.displayName).tag(sport)
                        }
                    }
                    if !Venue.choices(for: edit.sport).isEmpty {
                        Picker("Venue", selection: $edit.venue) {
                            Text("Not Set").tag(nil as Venue?)
                            ForEach(venueOptions, id: \.self) { venue in
                                Text(venue.displayName).tag(venue as Venue?)
                            }
                        }
                    }
                    Picker("How Hard It Felt", selection: $edit.perceivedExertion) {
                        Text("Not Set").tag(nil as Int?)
                        ForEach(1...10, id: \.self) { effort in
                            Text("\(effort)/10").tag(effort as Int?)
                        }
                    }
                }
                Section("Notes") {
                    TextField("Notes", text: $edit.notes, axis: .vertical)
                        .lineLimit(4...)
                }
            }
            .navigationTitle("Edit Activity")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") {
                        isSaving = true
                        Task {
                            if await onSave(edit) {
                                dismiss()
                            } else {
                                isSaving = false
                                isShowingSaveError = true
                            }
                        }
                    }
                    .disabled(isSaving)
                }
            }
            .alert("Couldn't Save Changes", isPresented: $isShowingSaveError) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    /// The selectable sports, plus the activity's own when it's another (e.g. imported from Health).
    private var sportOptions: [Sport] {
        Sport.selectable.contains(edit.sport) ? Sport.selectable : Sport.selectable + [edit.sport]
    }

    /// The venues for the sport, plus the activity's own when it's not one of them, e.g. a plain "outdoors"
    /// HealthKit recorded.
    private var venueOptions: [Venue] {
        let choices = Venue.choices(for: edit.sport)
        guard let venue = edit.venue, !choices.contains(venue) else { return choices }
        return [venue] + choices
    }
}
