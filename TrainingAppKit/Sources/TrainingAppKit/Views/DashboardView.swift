import SwiftUI

/// The Dashboard tab (IOS-109, see `docs/design/ios-redesign.md`): the first tab, which the app opens on. It shows the
/// current plan and the form card (IOS-110); the next workout, the latest activities and the first race follow
/// (IOS-111).
struct DashboardView: View {
    let viewModel: MicroCycleViewModel
    @State private var planState = CurrentPlanState.loading
    /// The day the cards are of; moves on when a new day begins, as on the week screen.
    @State private var today = Date.now

    /// What the cards are loaded for: again when the day, or the plans and races, change (``fitnessOutlookKey``).
    private struct LoadKey: Hashable {
        let today: Date
        let outlook: Int
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    CurrentPlanCardView(state: planState)
                    FormCardView(
                        card: viewModel.formCard(for: viewModel.period(containing: today).start, asOf: today, includesTotals: false),
                        showsTotals: false
                    )
                }
                .padding()
            }
            .navigationTitle("Dashboard")
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
                today = .now
            }
            // Also each time the tab is shown: the form graph reads today's days, which the week screen may not have
            // loaded. The two loads don't depend on each other.
            .task(id: LoadKey(today: today, outlook: viewModel.fitnessOutlookKey)) {
                async let state = viewModel.currentPlanState(after: planState, asOf: today)
                await viewModel.loadFormGraph(asOf: today)
                planState = await state
            }
        }
    }
}
