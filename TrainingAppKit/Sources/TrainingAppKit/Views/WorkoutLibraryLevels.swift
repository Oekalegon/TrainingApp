import SwiftUI
import TrainingCore

/// A push to the templates of one kind of one sport in the Workout Library (MVP2-162).
struct TemplateKindRoute: Hashable {
    let sport: Sport
    let kind: WorkoutKind
}

/// A push to the templates of one of the athlete's folders inside a kind (MVP2-162).
struct TemplateFolderRoute: Hashable {
    let sport: Sport
    let kind: WorkoutKind
    let folder: String
}

/// A row of a kind or folder: its symbol, name and how many templates it has.
struct TemplateGroupRow: View {
    let title: String
    let symbolName: String
    let count: Int

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName)
                .appFont(.title3)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(title)
            Spacer()
            Text("\(count)")
                .foregroundStyle(.secondary)
                .accessibilityLabel(count == 1 ? "1 workout" : "\(count) workouts")
        }
    }
}

/// One kind's screen (MVP2-162): the athlete's folders, each pushing ``TemplateFolderScreen``, then the templates in none.
struct TemplateKindScreen: View {
    let viewModel: WorkoutLibraryViewModel
    let route: TemplateKindRoute
    @State private var renaming: String?
    @State private var newName = ""
    @State private var pendingDelete: WorkoutLibraryViewModel.Entry?
    @State private var moving: WorkoutLibraryViewModel.Entry?

    var body: some View {
        let section = viewModel.kindSection(sport: route.sport, kind: route.kind)
        List {
            if let section {
                if !section.folders.isEmpty {
                    Section {
                        ForEach(section.folders) { folder in
                            NavigationLink(value: TemplateFolderRoute(sport: route.sport, kind: route.kind, folder: folder.name)) {
                                TemplateGroupRow(title: folder.name, symbolName: "folder", count: folder.entries.count)
                            }
                            .contextMenu {
                                Button("Rename Folder…", systemImage: "pencil") {
                                    newName = folder.name
                                    renaming = folder.name
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button("Rename", systemImage: "pencil") {
                                    newName = folder.name
                                    renaming = folder.name
                                }
                            }
                        }
                    }
                }
                Section {
                    TemplateEntryRows(entries: section.entries, pendingDelete: $pendingDelete, moving: $moving)
                }
            } else {
                ContentUnavailableView("No Workouts", systemImage: route.kind.symbolName)
            }
        }
        .navigationTitle(route.kind.displayName)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .modifier(TemplateEntryActions(viewModel: viewModel, pendingDelete: $pendingDelete, moving: $moving))
        .alert("Rename Folder", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let old = renaming {
                    Task { await viewModel.renameFolder(old, to: newName, sport: route.sport, kind: route.kind) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every workout in the folder moves with it. An empty name takes them out of the folder.")
        }
    }
}

/// One folder's screen (MVP2-162): its templates.
struct TemplateFolderScreen: View {
    let viewModel: WorkoutLibraryViewModel
    let route: TemplateFolderRoute
    @State private var pendingDelete: WorkoutLibraryViewModel.Entry?
    @State private var moving: WorkoutLibraryViewModel.Entry?

    var body: some View {
        let folder = viewModel.kindSection(sport: route.sport, kind: route.kind)?.folders.first { $0.name == route.folder }
        List {
            if let folder {
                TemplateEntryRows(entries: folder.entries, pendingDelete: $pendingDelete, moving: $moving)
            } else {
                ContentUnavailableView("No Workouts", systemImage: "folder")
            }
        }
        .navigationTitle(route.folder)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .modifier(TemplateEntryActions(viewModel: viewModel, pendingDelete: $pendingDelete, moving: $moving))
    }
}

/// Template rows, each pushing its detail, with Move to Folder and (for the athlete's own) Delete. What those open is
/// ``TemplateEntryActions``, put on the list: on a `ForEach` a sheet or dialog would be added to every row.
struct TemplateEntryRows: View {
    let entries: [WorkoutLibraryViewModel.Entry]
    @Binding var pendingDelete: WorkoutLibraryViewModel.Entry?
    @Binding var moving: WorkoutLibraryViewModel.Entry?

    var body: some View {
        ForEach(entries) { entry in
            NavigationLink(value: TemplateRoute(id: entry.id)) {
                WorkoutTemplateRow(entry: entry)
            }
            .swipeActions(edge: .trailing) {
                if entry.isCustom {
                    // Red by tint, not by role: a destructive swipe button takes the row away before
                    // the alert is answered, and Cancel doesn't bring it back.
                    Button("Delete", systemImage: "trash") { pendingDelete = entry }
                        .tint(.red)
                }
                Button("Move", systemImage: "folder") { moving = entry }
            }
            .contextMenu {
                Button("Move to Folder…", systemImage: "folder") { moving = entry }
            }
        }
    }
}

/// The Move to Folder sheet, the delete confirmation and the error alert of ``TemplateEntryRows``, once per list.
struct TemplateEntryActions: ViewModifier {
    let viewModel: WorkoutLibraryViewModel
    @Binding var pendingDelete: WorkoutLibraryViewModel.Entry?
    @Binding var moving: WorkoutLibraryViewModel.Entry?

    func body(content: Content) -> some View {
        content
            .sheet(item: $moving) { entry in
                MoveToFolderSheet(viewModel: viewModel, entry: entry)
            }
            // An alert, not a confirmation dialog: iOS 26 shows that as a popover from the view it is attached to (APP-81).
            .alert(
                "Delete this workout template?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                presenting: pendingDelete
            ) { entry in
                Button("Cancel", role: .cancel) {}
                Button("Delete Workout Template", role: .destructive) {
                    Task { await viewModel.deleteTemplate(id: entry.id) }
                }
            } message: { entry in
                Text(WorkoutTemplateDetailView.deleteMessage(planCount: entry.planCount))
            }
            .alert("Couldn't Change Workout Template", isPresented: Binding(
                get: { viewModel.actionError != nil }, set: { if !$0 { viewModel.actionError = nil } }
            ), presenting: viewModel.actionError) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }
}

/// Where the athlete files a template (MVP2-162): no folder, one of the folders of its kind, or a new one.
struct MoveToFolderSheet: View {
    let viewModel: WorkoutLibraryViewModel
    let entry: WorkoutLibraryViewModel.Entry
    @State private var newFolder = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    FolderChoiceRows(
                        names: viewModel.folderNames(sport: entry.template.sport, kind: entry.kind), selection: entry.folder
                    ) { move(to: $0) }
                } footer: {
                    Text("Folders are inside \(entry.kind.displayName).")
                }
                Section("New Folder") {
                    TextField("Name", text: $newFolder)
                        .onSubmit { move(to: newFolder) }
                    Button("Move to New Folder") { move(to: newFolder) }
                        .disabled(WorkoutTemplate.folderName(newFolder) == nil)
                }
                if !entry.isCustom {
                    Text("Built-in workouts are filed on this device only.")
                        .appFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Move to Folder")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func move(to folder: String?) {
        Task {
            if await viewModel.setFolder(folder, forTemplate: entry.id) { dismiss() }
        }
    }
}

/// "No Folder" and the folders, the chosen one with a check mark: in the Move to Folder sheet and the template editor.
struct FolderChoiceRows: View {
    let names: [String]
    let selection: String?
    let choose: (String?) -> Void

    var body: some View {
        choice(nil, title: "No Folder", symbol: "tray")
        ForEach(names, id: \.self) { name in
            choice(name, title: name, symbol: "folder")
        }
    }

    private func choice(_ name: String?, title: String, symbol: String) -> some View {
        Button {
            choose(name)
        } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                if name == selection {
                    Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(name == selection ? .isSelected : [])
    }
}
