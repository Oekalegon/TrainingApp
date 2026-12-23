import SwiftUI

/// In the planned workout card's place on an activity without a plan: a planned workout of the same day that looks like
/// what was done, and a button that links it (IOS-121).
struct ActivityPlanSuggestionCard: View {
    let title: String
    /// The plan's duration or distance, empty when unknown.
    let extent: String
    let isExtentEstimated: Bool
    let onLink: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Was this your planned workout?").appFont(.caption).foregroundStyle(.secondary)
            Text(title).appFont(.title3.weight(.semibold)).foregroundStyle(Color.accentColor)
            if !extent.isEmpty {
                Text(extent)
                    .monospacedDigit()
                    .accessibilityLabel(EstimateMarker.spoken(extent, isEstimated: isExtentEstimated))
            }
            Button("Link to This Workout", systemImage: "link", action: onLink)
                .buttonStyle(.bordered)
        }
        .padding(.vertical, 4)
    }
}
