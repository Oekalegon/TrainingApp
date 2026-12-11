import SwiftUI
import TrainingCore

/// More > Shoes (IOS-145): the pairs in use and the retired ones, each with the distance run in it. A tap edits a
/// pair; the add button creates one.
struct ShoesView: View {
    @State var viewModel: ShoesViewModel
    @State private var editing: ShoeDraft?

    var body: some View {
        List {
            if !viewModel.inUse.isEmpty {
                Section { rows(viewModel.inUse) }
            }
            if !viewModel.retired.isEmpty {
                Section("Retired") { rows(viewModel.retired) }
            }
        }
        .overlay {
            if viewModel.inUse.isEmpty && viewModel.retired.isEmpty {
                ContentUnavailableView(
                    "No Shoes", systemImage: "shoe.2",
                    description: Text("Add a pair to keep track of the distance you run in it."))
            }
        }
        .navigationTitle(MoreRoute.shoes.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Shoes", systemImage: "plus") { editing = viewModel.draft() }
            }
        }
        .task { await viewModel.reload() }
        .sheet(item: $editing) { draft in
            ShoeEditorSheet(viewModel: viewModel, draft: draft)
        }
        .alert(
            "Shoes", isPresented: Binding(get: { viewModel.errorMessage != nil && editing == nil }, set: { if !$0 { viewModel.errorMessage = nil } }),
            presenting: viewModel.errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }

    private func rows(_ shoes: [Shoe]) -> some View {
        ForEach(shoes) { shoe in
            Button {
                editing = viewModel.draft(shoe)
            } label: {
                LabeledContent {
                    Text(viewModel.distanceText(shoe))
                } label: {
                    Text(shoe.displayName)
                    if let defaults = viewModel.defaultsText(shoe) { Text(defaults) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
