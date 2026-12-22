#if os(macOS)
import SwiftUI
import TrainingCore

/// The inspector while a workout is chosen for a day (MAC-104): the library's workouts, and the ranked
/// list for the day. Picking one stores the plan.
struct WorkoutChooserView: View {
    let viewModel: MonthCalendarViewModel
    let day: Date
    @State private var query = ""
    @State private var suggestions: WorkoutSuggestionsViewModel?

    var body: some View {
        // Computed once: each read works out every workout's entry.
        let sections = viewModel.librarySections(matching: query)
        VStack(alignment: .leading, spacing: 8) {
            Text("New Workout")
                .appFont(.headline)
                .accessibilityAddTraits(.isHeader)
            DatePicker(
                "Date", selection: Binding(get: { day }, set: { viewModel.startPlanning(on: $0) }),
                in: viewModel.calendar.startOfDay(for: .now)..., displayedComponents: .date
            )
            // The athlete's days, as the calendar shows them.
            .environment(\.timeZone, viewModel.calendar.timeZone)
            HStack {
                Button("Find the Best Workout…", systemImage: "list.number") {
                    suggestions = WorkoutSuggestionsViewModel(model: viewModel.model, day: day, replacing: nil)
                }
                Spacer()
                Button("Cancel") { viewModel.cancelPlanning() }
                    // Esc clears a search first.
                    .keyboardShortcut(query.isEmpty ? .cancelAction : nil)
            }
            MacSearchField(prompt: "Search Workouts", text: $query)
        }
        .padding([.horizontal, .top])
        .frame(maxWidth: .infinity, alignment: .leading)
        Group {
            if sections.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                LibraryList(sections: sections, isSearching: !query.isEmpty) { entry in
                    Button {
                        Task { await viewModel.plan(templateID: entry.id, on: day) }
                    } label: {
                        WorkoutTemplateRow(entry: entry)
                            .padding(6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .disabled(viewModel.isCreating)
            }
        }
        .frame(maxHeight: .infinity)
        .task { await viewModel.reloadLibrary() }
        .sheet(isPresented: Binding(get: { suggestions != nil }, set: { if !$0 { suggestions = nil } })) {
            if let suggestions {
                WorkoutSuggestionsView(viewModel: suggestions) { ranked in
                    Task { await viewModel.plan(ranked, on: day) }
                }
                // A sheet on the Mac takes its content's size, and a list has none of its own.
                .frame(width: 520, height: 600)
            }
        }
    }
}
#endif
