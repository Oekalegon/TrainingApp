import SwiftUI
import TrainingCore

/// Developer ▸ Template Matches (APP-76): the done workouts whose name contains a text, each with its template and parameter
/// values, to see why Matched Workouts counts two of them as the same or not. Tap a row to compare the others with it. It
/// changes nothing and reads no health data, only the workouts and plans.
struct TemplateMatchesView: View {
    let model: TrainingModel

    struct Row: Identifiable {
        let id: UUID
        let date: Date
        let workout: StructuredWorkout
    }

    @State private var filter = "easy"
    @State private var rows: [Row] = []
    @State private var reference: UUID?
    @State private var isLoading = true

    var body: some View {
        // Filtered once per render, not again for the empty text and the rows.
        let shown = self.shown
        return List {
            Section {
                TextField("Name contains", text: $filter)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
            } footer: {
                Text("Done workouts whose planned workout's name contains this. Tap one to compare the others with it, with the 20 % tolerance Matched Workouts uses.")
            }
            Section {
                if isLoading {
                    ProgressView()
                } else if shown.isEmpty {
                    Text("No done workout found.").foregroundStyle(.secondary)
                }
                ForEach(shown) { row in
                    Button { reference = row.id } label: { rowView(row) }
                        .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Template Matches")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { await load() }
    }

    private var shown: [Row] {
        let text = filter.trimmingCharacters(in: .whitespaces)
        return rows.filter { text.isEmpty || $0.workout.name.localizedCaseInsensitiveContains(text) }
    }

    private var referenceRow: Row? { rows.first { $0.id == reference } }

    private func rowView(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(row.workout.name).appFont(.headline)
                Spacer()
                Text(row.date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
            }
            Text("Template: \(row.workout.templateID.map { String($0.uuidString.prefix(8)) } ?? "none")")
                .appFont(.caption)
            Text(parameters(of: row.workout)).appFont(.caption).foregroundStyle(.secondary)
            if let referenceRow {
                if referenceRow.id == row.id {
                    Text("Compared with").appFont(.caption.weight(.semibold)).foregroundStyle(.tint)
                } else {
                    let result = TemplateMatchDiagnosis.diagnose(row.workout, against: referenceRow.workout)
                    Text(result.text).appFont(.caption.weight(.semibold))
                        .foregroundStyle(result == .matches ? Color.green : Color.red)
                }
            }
        }
        .contentShape(Rectangle())
    }

    private func parameters(of workout: StructuredWorkout) -> String {
        guard let values = workout.parameterValues else { return "No parameter values" }
        if values.isEmpty { return "No parameters" }
        return values.sorted { $0.key < $1.key }
            .map { "\($0.key) \($0.value.formatted(.number.precision(.fractionLength(0...1))))" }.joined(separator: ", ")
    }

    private func load() async {
        defer { isLoading = false }
        guard let plans = try? await model.stores.planStore.plans(in: .distantPast ... .distantFuture) else { return }
        rows = plans.compactMap { plan in
            guard plan.completedActivityID != nil, let workout = model.workouts.first(where: { $0.id == plan.workoutID }) else { return nil }
            return Row(id: plan.id, date: plan.date, workout: workout)
        }
        .sorted { $0.date > $1.date }
    }
}
