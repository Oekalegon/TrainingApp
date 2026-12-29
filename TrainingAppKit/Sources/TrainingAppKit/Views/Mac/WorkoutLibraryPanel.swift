#if os(macOS)
import SwiftUI
import TrainingCore

/// The workout library beside the calendar (MAC-104): the workouts that can be planned, by sport. One
/// dragged onto a day starts a plan there; a click shows it in the inspector.
struct WorkoutLibraryPanel: View {
    let viewModel: MonthCalendarViewModel
    @Binding var drag: CalendarDrag?
    @State private var query = ""
    /// The workout a new folder is being named for.
    @State fileprivate var newFolderFor: WorkoutLibraryViewModel.Entry?
    @State private var newFolderName = ""

    var body: some View {
        // Computed once: each read works out every workout's entry.
        let sections = viewModel.librarySections(matching: query)
        VStack(spacing: 0) {
            MacSearchField(prompt: "Search Workouts", text: $query)
                .padding(8)
            if let loadError = viewModel.library.loadError {
                Text(loadError)
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            }
            if sections.isEmpty {
                ContentUnavailableView.search(text: query)
                    .frame(maxHeight: .infinity)
            } else {
                LibraryList(sections: sections, isSearching: !query.isEmpty, fileTemplate: file) { row($0) }
            }
        }
        .alert("New Folder", isPresented: Binding(get: { newFolderFor != nil }, set: { if !$0 { newFolderFor = nil } })) {
            TextField("Name", text: $newFolderName)
            Button("Move") {
                if let entry = newFolderFor {
                    let name = newFolderName
                    Task { await viewModel.library.setFolder(name, forTemplate: entry.id) }
                }
                newFolderName = ""
            }
            .disabled(newFolderName.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) { newFolderName = "" }
        } message: {
            if let entry = newFolderFor {
                Text(entry.isCustom
                    ? "A folder inside \(entry.kind.displayName)."
                    : "A folder inside \(entry.kind.displayName). Built-in workouts are filed on this Mac only.")
            }
        }
    }

    /// Files a workout dragged onto a folder (or onto its kind, for none), when it is of that kind and sport (MVP2-162).
    private func file(_ id: UUID, in folder: String?, of kind: WorkoutLibraryViewModel.KindSection) -> Bool {
        guard let entry = viewModel.library.entry(templateID: id), entry.kind == kind.kind, entry.template.sport == kind.sport
        else { return false }
        Task { await viewModel.library.setFolder(folder, forTemplate: id) }
        return true
    }

    private func row(_ entry: WorkoutLibraryViewModel.Entry) -> some View {
        let isSelected = viewModel.selectedTemplateID == entry.id
        return WorkoutTemplateRow(entry: entry)
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
            .onTapGesture { viewModel.select(templateID: entry.id) }
            .onDrag {
                let dragged = CalendarDrag.template(entry.id)
                drag = dragged
                return NSItemProvider(object: dragged.text as NSString)
            }
            .contextMenu { menu(entry) }
            // The panel can be narrow: the whole names on hovering.
            .help("\(entry.template.name): \(entry.defaultTitle). Drag onto a day to plan it.")
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { viewModel.select(templateID: entry.id) }
    }

    /// The details, planning without a drag (for the keyboard and VoiceOver), and the builder.
    @ViewBuilder private func menu(_ entry: WorkoutLibraryViewModel.Entry) -> some View {
        Button("Show Details") { viewModel.select(templateID: entry.id) }
        Button("Plan Workout") {
            Task { await viewModel.plan(templateID: entry.id, on: viewModel.defaultPlanningDay()) }
        }
        Divider()
        if entry.isCustom {
            Button("Edit…") { viewModel.editTemplate(id: entry.id) }
        }
        Button("Duplicate…") { viewModel.duplicateTemplate(id: entry.id) }
        folderMenu(entry)
        if entry.isCustom {
            Divider()
            Button("Delete…", role: .destructive) { viewModel.askToDeleteTemplate(id: entry.id) }
        }
    }
}

extension WorkoutLibraryPanel {
    /// Filing without a drag (MVP2-162): the folders of the workout's kind, no folder, or a new one.
    @ViewBuilder fileprivate func folderMenu(_ entry: WorkoutLibraryViewModel.Entry) -> some View {
        let library = viewModel.library
        Menu("Move to Folder") {
            Button("No Folder") { Task { await library.setFolder(nil, forTemplate: entry.id) } }
                .disabled(entry.folder == nil)
            let names = library.folderNames(sport: entry.template.sport, kind: entry.kind)
            if !names.isEmpty { Divider() }
            ForEach(names, id: \.self) { name in
                Button(name) { Task { await library.setFolder(name, forTemplate: entry.id) } }
                    .disabled(entry.folder == name)
            }
            Divider()
            Button("New Folder…") { newFolderFor = entry }
        }
    }
}

/// The inspector on a workout selected in the library: what it consists of, and planning it.
struct TemplateInspectorView: View {
    let viewModel: MonthCalendarViewModel
    let entry: WorkoutLibraryViewModel.Entry

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(entry.template.name, systemImage: entry.template.sport.symbolName(venue: entry.template.venue))
                        .appFont(.headline)
                    Text(entry.template.sport.displayName(venue: entry.template.venue))
                        .foregroundStyle(.secondary)
                }
                Button("Plan Workout", systemImage: "calendar.badge.plus") {
                    Task { await viewModel.plan(templateID: entry.id, on: viewModel.defaultPlanningDay()) }
                }
                .disabled(viewModel.isCreating)
                .help("Plan this workout, or drag it onto a day")
                HStack {
                    if entry.isCustom {
                        Button("Edit…", systemImage: "pencil") { viewModel.editTemplate(id: entry.id) }
                    }
                    Button("Duplicate…", systemImage: "plus.square.on.square") { viewModel.duplicateTemplate(id: entry.id) }
                        .help(entry.isCustom
                            ? "Make a copy to change"
                            : "Built-in workouts can't be changed: make your own version")
                }
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                    row("Default", entry.defaultTitle)
                    if let load = entry.expectedLoad {
                        let text = "\(Int(load.rounded()))"
                        row("Training Load (TRIMP)", text, spoken: EstimateMarker.spoken(text, isEstimated: true))
                    }
                    row("In Your Plan", entry.planCount == 0
                        ? "Not planned yet" : WorkoutTemplateDetailView.planCountText(entry.planCount))
                    if let next = entry.nextPlannedDate {
                        row("Next", next.formatted(
                            Date.FormatStyle(calendar: viewModel.calendar, timeZone: viewModel.calendar.timeZone)
                                .weekday(.wide).day().month(.wide)
                        ))
                    }
                }
                TemplateCourseRow(viewModel: viewModel.library, templateID: entry.id, isCompact: true)
                if !entry.template.parameters.isEmpty {
                    section("Parameters") {
                        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                            ForEach(entry.template.parameters) { parameter in
                                row(parameter.name, text(of: parameter))
                            }
                        }
                    }
                }
                if !entry.blockCards.isEmpty {
                    section("Steps") { WorkoutStepCardList(blocks: entry.blockCards) }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "20:00 (10:00 to 40:00)".
    private func text(of parameter: WorkoutTemplateParameter) -> String {
        let value = parameter.formatted(parameter.defaultValue)
        guard let range = parameter.range else { return value }
        return "\(value) (\(parameter.formatted(range.lowerBound)) to \(parameter.formatted(range.upperBound)))"
    }

    private func row(_ label: String, _ value: String, spoken: String? = nil) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).accessibilityLabel(spoken ?? value)
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).appFont(.subheadline.weight(.semibold))
            content()
        }
    }
}
#endif
