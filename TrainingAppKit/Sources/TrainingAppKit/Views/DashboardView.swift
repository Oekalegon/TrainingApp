import SwiftUI

/// The Dashboard tab (IOS-109, see `docs/design/ios-redesign.md`): the first tab. It shows the current plan and the form
/// card (IOS-110); the next workout, the latest activities and the first race follow (IOS-111).
struct DashboardView: View {
    let viewModel: MicroCycleViewModel
    @State private var plan: CurrentPlan?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    CurrentPlanCardView(plan: plan)
                    FormCardView(card: viewModel.formCard(for: viewModel.period(containing: .now).start, includesTotals: false), showsTotals: false)
                }
                .padding()
            }
            .navigationTitle("Dashboard")
            // Loaded again whenever the tab is shown, and when the plan changes; the form graph reads today's days, which
            // the week screen may not have loaded.
            .task(id: viewModel.fitnessOutlookKey) {
                plan = await viewModel.currentPlan()
                await viewModel.loadFormGraph()
            }
        }
    }
}
