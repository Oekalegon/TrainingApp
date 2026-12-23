import SwiftUI
import TrainingCore

/// Adds or changes a pair of shoes (IOS-145): its brand, model, version and nickname, the distance already on it
/// and the workouts it is worn for by default; for a pair that exists, retiring and deleting it.
struct ShoeEditorSheet: View {
    let viewModel: ShoesViewModel
    @State var draft: ShoeDraft
    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var isConfirmingDelete = false
    @FocusState private var focus: SuggestingField?

    private enum SuggestingField { case brand, model }

    private var shoe: Shoe? { (viewModel.inUse + viewModel.retired).first { $0.id == draft.id } }

    /// The pair with what has been changed on the screen, so that retiring it or using it again doesn't drop
    /// those changes.
    private func edited(_ shoe: Shoe) -> Shoe {
        draft.build() ?? shoe
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    suggestingField("Brand", text: $draft.brand, field: .brand, suggestions: viewModel.brands)
                    suggestingField("Model", text: $draft.model, field: .model, suggestions: viewModel.models(of: draft.brand))
                    TextField("Version", text: $draft.version)
                        .autocorrectionDisabled()
                    TextField("Nickname (Optional)", text: $draft.name)
                }
                Section {
                    HStack {
                        TextField("0", text: $draft.startingDistance)
                            .accessibilityLabel("Starting distance in \(draft.unit)")
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Text(draft.unit)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Starting Distance")
                } footer: {
                    Text("What the pair had already run when you added it. Its activities are counted on top.")
                }
                if shoe?.isRetired != true {
                    Section {
                        TagFlowLayout(spacing: 8) {
                            ForEach(ShoeKind.allCases, id: \.self) { kind in
                                TagPill(title: kind.displayName, isOn: draft.defaultKinds.contains(kind)) {
                                    draft.defaultKinds.formSymmetricDifference([kind])
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    } header: {
                        Text("Default For")
                    } footer: {
                        Text("New runs, walks and hikes of these kinds get this pair. Choosing one takes it from the pair that had it.")
                    }
                }
                if let shoe {
                    Section {
                        if shoe.isRetired {
                            Button("Use Again") { run { await viewModel.bringBack(edited(shoe)) } }
                        } else {
                            Button("Retire") { run { await viewModel.retire(edited(shoe)) } }
                        }
                        Button("Delete", role: .destructive) { isConfirmingDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(isSaving)
            .navigationTitle(draft.isNew ? "New Shoes" : "Edit Shoes")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") { run { await viewModel.save(draft) } }
                        .disabled(!draft.isValid || isSaving)
                }
            }
            // An alert, not a confirmation dialog: iOS 26 shows that as a popover from the view it is attached to (APP-81).
            .alert("Delete these shoes?", isPresented: $isConfirmingDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    if let shoe { run { await viewModel.delete(shoe) } }
                }
            } message: {
                Text("A pair you have worn is retired instead, so its activities keep it.")
            }
            .alert(
                "Couldn't Save", isPresented: Binding(get: { viewModel.errorMessage != nil }, set: { if !$0 { viewModel.errorMessage = nil } }),
                presenting: viewModel.errorMessage
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { Text($0) }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    /// A text field that completes what is typed from the known values and the athlete's earlier ones, with a menu
    /// to browse them all; any other value can be typed.
    @ViewBuilder
    private func suggestingField(_ title: String, text: Binding<String>, field: SuggestingField, suggestions: [String]) -> some View {
        HStack {
            TextField(title, text: text)
                .autocorrectionDisabled()
                .focused($focus, equals: field)
            if !suggestions.isEmpty {
                Menu {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button(suggestion) { text.wrappedValue = suggestion }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Choose a \(title.lowercased())")
            }
        }
        if focus == field {
            ForEach(ShoeCatalog.completions(of: text.wrappedValue, in: suggestions), id: \.self) { suggestion in
                Button {
                    text.wrappedValue = suggestion
                } label: {
                    Label(suggestion, systemImage: "text.badge.plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
        }
    }

    /// Runs a change and closes the sheet when it worked.
    private func run(_ change: @escaping () async -> Bool) {
        isSaving = true
        Task {
            if await change() { dismiss() }
            isSaving = false
        }
    }
}
