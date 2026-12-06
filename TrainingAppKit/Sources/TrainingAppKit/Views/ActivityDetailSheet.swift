import SwiftUI
import TrainingCore

/// A completed activity's detail, as the week screen and the Dashboard present it in a sheet.
struct ActivityDetailSheet: View {
    let viewModel: MicroCycleViewModel
    let activity: Activity

    var body: some View {
        // Its own NavigationStack: a sheet doesn't inherit the presenting view's navigation bar, and
        // ActivityDetailView's .navigationTitle needs one to render into. Dismissal is the standard swipe-down gesture
        // every sheet gets for free -- no explicit close button.
        NavigationStack {
            ActivityDetailView(
                viewModel: viewModel.activityDetailViewModel(for: activity),
                onResolveOverlap: { id in await viewModel.resolveOverlap(deleting: id) },
                onDelete: { await viewModel.deleteActivity(activity) },
                onJoin: { other in await viewModel.joinActivities(activity, with: other) },
                onUnjoin: { await viewModel.unjoinActivity(activity) },
                loadComponents: { await viewModel.joinedComponents(of: activity) },
                onLinkPlan: { await viewModel.linkActivity(activity, toPlan: $0) },
                onUnlinkPlan: { await viewModel.unlinkActivity(activity) },
                onSetSport: { await viewModel.setActivitySport(activity, sport: $0, venue: $1) }
            )
        }
    }
}
