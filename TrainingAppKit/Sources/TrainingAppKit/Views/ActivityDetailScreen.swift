import SwiftUI
import TrainingCore

/// A completed activity's detail, pushed onto the tab's navigation stack from the week screen and the Dashboard
/// (IOS-117): the back button returns to the list.
struct ActivityDetailScreen: View {
    let viewModel: MicroCycleViewModel
    let activity: Activity

    var body: some View {
        ActivityDetailView(
            viewModel: viewModel.activityDetailViewModel(for: activity),
            onResolveOverlap: { id in await viewModel.resolveOverlap(deleting: id) },
            onDelete: { await viewModel.deleteActivity(activity) },
            onJoin: { other in await viewModel.joinActivities(activity, with: other) },
            onUnjoin: { await viewModel.unjoinActivity(activity) },
            loadComponents: { await viewModel.joinedComponents(of: activity) },
            onLinkPlan: { await viewModel.linkActivity(activity, toPlan: $0) },
            onUnlinkPlan: { await viewModel.unlinkActivity(activity) },
            onEdit: { edit in
                await viewModel.editActivity(activity, with: edit).map { viewModel.activityDetailViewModel(for: $0) }
            }
        )
    }
}
