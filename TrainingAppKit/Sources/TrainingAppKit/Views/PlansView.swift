import Charts
import SwiftUI
import TrainingCore

/// The list of every training plan with its status,
/// and for each plan activate, archive, duplicate, rename and delete, plus a preview of a draft's
/// projected form against the active plan's. Only the active plan shows in the calendar, the
/// micro-cycle view and on the Watch; the footer says so.
private struct PlansListView: View {
    let viewModel: PlansViewModel
    /// The plan a swipe or menu asked to delete, until the athlete confirms.
    @State private var pendingDelete: PlansViewModel.Entry?
    /// The plan a menu asked to archive, until the athlete confirms.
    @State private var pendingArchive: PlansViewModel.Entry?
    /// The plan being renamed, with the name typed so far.
    @State private var renaming: PlansViewModel.Entry?
    @State private var newName = ""

    var body: some View {
        List {
            if !viewModel.isAvailable {
                Text("Training plans aren't available in this build.")
                    .foregroundStyle(.secondary)
            } else {
                if let loadError = viewModel.loadError {
                    Text(loadError).foregroundStyle(.secondary)
                }
                if viewModel.entries.isEmpty, viewModel.hasLoaded {
                    ContentUnavailableView(
                        "No Plans Yet", systemImage: "list.bullet.rectangle",
                        description: Text("A plan appears here as soon as you plan a workout.")
                    )
                }
                if viewModel.hasLoaded, !viewModel.entries.isEmpty, !viewModel.entries.contains(where: \.isActive) {
                    Section("Active") {
                        Text("No plan is active, so the calendar and your Apple Watch show no planned workouts. Activate a plan below.")
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(PlanSection.allCases) { section in
                    let rows = viewModel.entries.filter { section.contains($0.plan.status) }
                    if !rows.isEmpty {
                        Section {
                            ForEach(rows) { entry in
                                NavigationLink(value: PlansView.Destination.plan(entry.id)) {
                                    PlanRow(entry: entry)
                                }
                                .swipeActions(edge: .trailing) {
                                    // The active plan is archived, not deleted, so the calendar isn't emptied by a swipe.
                                    if !entry.isActive {
                                        // Red by tint, not by role: a destructive button takes the row away before the
                                        // alert is answered.
                                        Button("Delete", systemImage: "trash") { pendingDelete = entry }
                                            .tint(.red)
                                            .disabled(!entry.canDelete || viewModel.isWorking)
                                    }
                                }
                                .swipeActions(edge: .leading) {
                                    if !entry.isActive {
                                        Button("Activate", systemImage: "checkmark.circle") {
                                            Task { await viewModel.activate(entry) }
                                        }
                                        .tint(.green)
                                        .disabled(viewModel.isWorking)
                                    }
                                }
                                .contextMenu { actions(for: entry) }
                            }
                        } header: {
                            Text(section.title)
                        } footer: {
                            if section == .active {
                                Text("Only the active plan shows in the calendar and the micro-cycle view, counts towards your fitness and form, and is sent to your Apple Watch.")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("All Plans")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await viewModel.reload() }
        .modifier(ArchivePlanConfirmation(pending: $pendingArchive) { await viewModel.archive($0) })
        // An alert for the reason ``ArchivePlanConfirmation`` is one.
        .alert(
            "Delete this plan?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { entry in
            Button("Cancel", role: .cancel) {}
            Button("Delete Plan", role: .destructive) { Task { await viewModel.delete(entry) } }
        } message: { entry in
            Text(PlanText.deleteMessage(for: entry))
        }
        .alert("Rename Plan", isPresented: Binding(
            get: { renaming != nil }, set: { if !$0 { renaming = nil } }
        )) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                if let entry = renaming { Task { await viewModel.rename(entry, to: newName) } }
            }
        }
    }

    /// The actions on one plan, as a context menu.
    @ViewBuilder
    private func actions(for entry: PlansViewModel.Entry) -> some View {
        if !entry.isActive {
            Button("Activate", systemImage: "checkmark.circle") { Task { await viewModel.activate(entry) } }
        }
        Button("Rename", systemImage: "pencil") {
            newName = entry.plan.name
            renaming = entry
        }
        Button("Duplicate", systemImage: "plus.square.on.square") { Task { await viewModel.duplicate(entry) } }
        if entry.plan.status != .archived {
            Button("Archive", systemImage: "archivebox") { pendingArchive = entry }
        }
        if entry.canDelete, !entry.isActive {
            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = entry }
        }
    }
}

/// Plans (MVP5-125, IOS-112), pushed from the More tab: opens on the active plan, with a toolbar button for a
/// new plan and one for the list of every plan (active, drafts, archived). Only the active plan shows in the
/// calendar, the micro-cycle view and on the Watch. It has no stack of its own: it is pushed onto More's.
///
/// Everything it pushes goes onto that stack's path. A screen pushed with `navigationDestination(isPresented:)` or
/// `(item:)` sits above the path, so a row's link on it would push the plan *underneath* it: the plan showed for a
/// moment, the list came back over it, and Back then walked through every plan tapped.
struct PlansView: View {
    /// What the enclosing stack can show beyond the active plan.
    enum Destination: Hashable {
        case list
        case plan(UUID)
    }

    @State private var viewModel: PlansViewModel
    private let microCycleViewModel: MicroCycleViewModel
    /// More's path. The list is appended to it rather than linked to: a link in the toolbar's button group doesn't push.
    @Binding private var path: NavigationPath
    /// The day the add-race sheet is for, while it is shown.
    @State private var addingEntryDate: DayAddDate?
    /// Bumped when a race is added, so an open plan's projection reads it.
    @State private var previewRefresh = 0
    /// The Create Plan wizard (MVP5-146), while it is shown.
    @State private var creatingPlan: CreatingPlan?

    init(microCycleViewModel: MicroCycleViewModel, path: Binding<NavigationPath>) {
        _path = path
        self.microCycleViewModel = microCycleViewModel
        _viewModel = State(initialValue: microCycleViewModel.plansViewModel())
    }

    var body: some View {
        Group {
            if !viewModel.isAvailable {
                ContentUnavailableView("Plans Unavailable", systemImage: "list.bullet.rectangle",
                    description: Text("Training plans aren't available in this build."))
            } else if let active = viewModel.activeEntry {
                PlanDetailView(viewModel: viewModel, planID: active.id, refreshToken: previewRefresh)
            } else if viewModel.hasLoaded {
                ContentUnavailableView {
                    Label("No Active Plan", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("No plan is active, so the calendar and your Apple Watch show no planned workouts. Activate a plan from the list, or create one.")
                } actions: {
                    Button("Show All Plans") { path.append(Destination.list) }
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(viewModel.activeEntry?.plan.name ?? "Plans")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if viewModel.isAvailable {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("All Plans", systemImage: "list.bullet") { path.append(Destination.list) }
                    Menu("Add", systemImage: "plus") {
                        Button("New Plan…", systemImage: "list.bullet.rectangle") {
                            creatingPlan = CreatingPlan(viewModel: microCycleViewModel.createPlanViewModel())
                        }
                        .disabled(viewModel.isWorking)
                        Button("Add Race…", systemImage: "flag.checkered") {
                            addingEntryDate = DayAddDate(date: viewModel.today())
                        }
                    }
                }
            }
        }
        .navigationDestination(for: Destination.self) { destination in
            switch destination {
            case .list: PlansListView(viewModel: viewModel)
            case .plan(let id): PlanDetailView(viewModel: viewModel, planID: id, refreshToken: previewRefresh)
            }
        }
        .task { await viewModel.reload() }
        .sheet(item: $addingEntryDate, onDismiss: {
            previewRefresh += 1
            Task { await viewModel.reload() }
        }) { entryDate in
            AddRaceSheet(viewModel: microCycleViewModel.raceSheetViewModel(date: entryDate.date))
        }
        .sheet(item: $creatingPlan) { creating in
            CreatePlanView(viewModel: creating.viewModel) { plan in
                // Read before the wait: the athlete may go elsewhere while the plan is taken in, and it
                // must not then open on top of what they went to.
                let depth = path.count
                Task {
                    await viewModel.planWasCreated(plan)
                    if path.count == depth { path.append(Destination.plan(plan.id)) }
                }
            }
        }
        .alert("Couldn't Change the Plan", isPresented: Binding(
            get: { viewModel.actionError != nil }, set: { if !$0 { viewModel.actionError = nil } }
        ), presenting: viewModel.actionError) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }
}

/// A Create Plan wizard being shown; identifiable so the sheet can be presented by item.
private struct CreatingPlan: Identifiable {
    let id = UUID()
    let viewModel: CreatePlanViewModel
}

/// The groups the plans are listed in.
private enum PlanSection: CaseIterable, Identifiable {
    case active, drafts, past

    var id: Self { self }

    var title: String {
        switch self {
        case .active: "Active"
        case .drafts: "Drafts"
        case .past: "Archived"
        }
    }

    func contains(_ status: PlanStatus) -> Bool {
        switch self {
        case .active: status == .active
        case .drafts: status == .draft
        case .past: status == .archived || status == .cancelled
        }
    }
}

extension PlanStatus {
    /// The status as shown to the athlete.
    var displayName: String {
        switch self {
        case .draft: "Draft"
        case .active: "Active"
        case .archived: "Archived"
        case .cancelled: "Cancelled"
        }
    }
}

/// One plan's row: its name, status and how many workouts it holds.
private struct PlanRow: View {
    let entry: PlansViewModel.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(entry.plan.name).appFont(.body)
                if entry.isActive {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                }
            }
            Text(PlanText.summary(of: entry))
                .appFont(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.plan.name), \(entry.plan.status.displayName), \(PlanText.summary(of: entry))")
    }
}

/// Text shared by the plan list and its detail screen.
enum PlanText {
    /// What deleting the plan removes, said before it is done.
    static func deleteMessage(for entry: PlansViewModel.Entry) -> String {
        let removed = switch entry.workoutCount {
        case 0: "“\(entry.plan.name)” is removed from your account."
        case 1: "“\(entry.plan.name)” and its planned workout are removed from your account."
        default: "“\(entry.plan.name)” and its \(entry.workoutCount) planned workouts are removed from your account."
        }
        return removed + " This can't be undone."
    }

    /// What archiving the plan does, said before it is done; for the active plan, what goes with it.
    static func archiveMessage(for entry: PlansViewModel.Entry) -> String {
        let kept = "The plan is kept, and you can activate it again later."
        guard entry.isActive else { return kept }
        return kept + " Until then no plan is active, so the calendar and your Apple Watch show no planned workouts."
    }

    /// "12 workouts · 3 Nov – 21 Dec", or "No workouts".
    static func summary(of entry: PlansViewModel.Entry) -> String {
        guard entry.workoutCount > 0 else { return "No workouts" }
        let count = entry.workoutCount == 1 ? "1 workout" : "\(entry.workoutCount) workouts"
        guard let span = entry.dateSpan else { return count }
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return "\(count) · \(span.lowerBound.formatted(format)) – \(span.upperBound.formatted(format))"
    }
}
