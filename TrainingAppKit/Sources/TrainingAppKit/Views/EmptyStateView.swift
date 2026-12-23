import SwiftUI

/// Inline prompt shown instead of the week's content until a Health import has completed and while no
/// plan is loaded (first launch, before HealthKit authorization/initial sync; see
/// ``MicroCycleViewModel/showsEmptyState``) — design doc §2.1. MVP 1 has no
/// dedicated onboarding screen; this is the whole first-run experience.
struct EmptyStateView: View {
    let isConnecting: Bool
    let connect: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "heart.text.square")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("No training data yet")
                .appFont(.headline)
            Text("Connect Health data to import your workouts and see your training load.")
                .appFont(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action: connect) {
                if isConnecting {
                    ProgressView()
                } else {
                    Text("Connect Health Data")
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isConnecting)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
