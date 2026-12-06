import SwiftUI

/// The Dashboard's first card (IOS-110): the plan's name, the phase and meso-cycle today's micro-cycle belongs to, and
/// how far into the plan today is. Without a plan it says so, rather than leaving a gap.
struct CurrentPlanCardView: View {
    /// `nil` while loading and when there is no plan holding today.
    let plan: CurrentPlan?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let plan {
                Text(plan.name)
                    .font(.title3.bold())
                Text(plan.context.planLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(plan.context.spokenPlanLine)
                Text(plan.positionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                ProgressBarView(fraction: plan.progress)
                    .accessibilityHidden(true)
            } else {
                Text("No current plan")
                    .font(.title3.bold())
                Text("Plans are under More ▸ Plans.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .cardStyle(.filled)
    }
}
