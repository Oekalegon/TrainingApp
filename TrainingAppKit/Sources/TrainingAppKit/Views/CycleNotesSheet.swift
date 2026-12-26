import SwiftUI
import TrainingCore

/// The notes of the cycles a week lies in (KIT-38): why the micro-, meso- and macro-cycle are shaped as they are,
/// each editable. Opened from the dates at the top of the week view.
struct CycleNotesSheet: View {
    let viewModel: MicroCycleViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [CycleNoteEntry]
    private let original: [CycleNoteEntry]
    @State private var isSaving = false
    @State private var saveFailed = false

    init(viewModel: MicroCycleViewModel, periodStart: Date) {
        self.viewModel = viewModel
        let entries = viewModel.cycleNoteEntries(for: periodStart)
        _entries = State(initialValue: entries)
        original = entries
    }

    var body: some View {
        NavigationStack {
            Form {
                ForEach($entries) { $entry in
                    Section(header(of: entry)) {
                        TextField(
                            "Notes on \(entry.title)", text: $entry.notes,
                            prompt: Text("Why it is shaped like this"), axis: .vertical
                        )
                        .labelsHidden()
                        .accessibilityLabel("Notes on \(entry.title)")
                        .lineLimit(3...10)
                    }
                }
                if saveFailed {
                    Text("The notes couldn't be saved.").foregroundStyle(.red)
                }
            }
            .navigationTitle("Cycle Notes")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(isSaving || entries == original)
                }
            }
            // A swipe down would lose what was typed.
            .interactiveDismissDisabled(entries != original)
        }
    }

    private func header(of entry: CycleNoteEntry) -> String {
        let level = switch entry.level {
        case .macro: "Macro-Cycle"
        case .meso: "Meso-Cycle"
        case .micro: "Micro-Cycle"
        }
        return "\(level) · \(entry.title)"
    }

    private func save() {
        isSaving = true
        // Only what was edited, so a note changed on the Mac meanwhile isn't put back.
        let changed = entries.filter { !original.contains($0) }
        Task {
            if await viewModel.saveCycleNotes(changed) {
                dismiss()
            } else {
                saveFailed = true
                isSaving = false
            }
        }
    }
}
