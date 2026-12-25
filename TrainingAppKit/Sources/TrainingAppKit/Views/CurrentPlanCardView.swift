import SwiftUI

/// The Dashboard's first card (IOS-110): the plan's name, the phase and meso-cycle today's micro-cycle belongs to, and
/// how far into the plan today is, or, before the plan starts, when it does. Without a plan, while loading and when loading failed it says so, rather than
/// leaving a gap.
struct CurrentPlanCardView: View {
    let state: CurrentPlanState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch state {
            case .plan(let plan):
                Text(plan.name)
                    .appFont(.title3.bold())
                Text(plan.context.planLine)
                    .appFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(plan.context.spokenPlanLine)
                Text(plan.positionText)
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
                ProgressBarView(fraction: plan.progress)
                    .accessibilityHidden(true)
            case .upcoming(let plan, let startText):
                Text(plan.name)
                    .appFont(.title3.bold())
                Text(startText)
                Text(plan.context.planLine)
                    .appFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(plan.context.spokenPlanLine)
                Text(plan.lengthText)
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            case .loading:
                Text("Current plan")
                    .appFont(.title3.bold())
                ProgressBarView(fraction: nil)
                    .accessibilityHidden(true)
            case .none:
                Text("No current plan")
                    .appFont(.title3.bold())
                Text("Create one under More ▸ Plans.")
                    .appFont(.footnote)
                    .foregroundStyle(.secondary)
            case .failed:
                Text("Current plan")
                    .appFont(.title3.bold())
                Text("The plan couldn't be loaded.")
                    .appFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .cardStyle(.filled)
    }
}
