import SwiftUI

/// The notes of the planned workout an activity completed (KIT-37), as a row of its "Planned Workout" section.
struct PlanNotesRow: View {
    let notes: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Plan notes").appFont(.caption).foregroundStyle(.secondary)
            Text(notes)
        }
        .accessibilityElement(children: .combine)
    }
}
