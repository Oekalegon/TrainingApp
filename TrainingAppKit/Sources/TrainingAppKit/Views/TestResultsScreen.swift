import SwiftUI
import TrainingCore

/// ``TestResultsView`` on the iPhone (TRN-58): a tapped result pushes its activity.
struct TestResultsScreen: View {
    let viewModel: MicroCycleViewModel
    @State private var selected: Activity?

    var body: some View {
        TestResultsView(model: viewModel.model) { entry in
            Task { selected = try? await viewModel.model.stores.activityStore.activity(id: entry.id) }
        }
        .navigationDestination(item: $selected) { activity in
            ActivityDetailScreen(viewModel: viewModel, activity: activity)
        }
    }
}
