import SwiftUI
import TrainingCore

/// A completed activity's detail, pushed onto the tab's navigation stack from the week screen, the Dashboard, More and
/// the search results (IOS-117): the back button returns to the list.
struct ActivityDetailScreen: View {
    let viewModel: MicroCycleViewModel
    let activity: Activity
    /// Called after anything done here that changes what a list shows, such as an edit or a dismissed warning.
    var onChange: () -> Void = {}
    /// The joined activity, once this one was joined with another: the screen then shows it (IOS-121).
    @State private var joined: Activity?
    /// For "Save as Course" (IOS-164); made once the screen is shown.
    @State private var courses: CoursesViewModel?
    /// The Test Result section's "All Results" (TRN-58).
    @State private var isShowingTestResults = false

    var body: some View {
        let shown = joined ?? activity
        ActivityDetailView(
            viewModel: viewModel.activityDetailViewModel(for: shown),
            onResolveOverlap: { id in
                await viewModel.resolveOverlap(deleting: id)
                onChange()
            },
            onDelete: {
                await viewModel.deleteActivity(shown)
                onChange()
            },
            onJoin: { other in
                guard let result = await viewModel.joinActivities(shown, with: other) else { return false }
                joined = result
                onChange()
                return true
            },
            onUnjoin: { changed(await viewModel.unjoinActivity(shown)) },
            onDismissOverlap: { other in changed(await viewModel.dismissOverlap(shown, with: other)) },
            loadComponents: { await viewModel.joinedComponents(of: shown) },
            onLinkPlan: { changed(await viewModel.linkActivity(shown, toPlan: $0)) },
            onUnlinkPlan: { changed(await viewModel.unlinkActivity(shown)) },
            onEdit: { edit in changed(await viewModel.editActivity(shown, with: edit) != nil) },
            loadOwnTags: { await viewModel.ownActivityTags() },
            courses: courses,
            loadProgression: { await viewModel.templateProgress(for: shown) },
            loadTestResult: { await viewModel.performanceTest(for: shown) }
        )
        .task { if courses == nil { courses = CoursesViewModel(model: viewModel.model) } }
        .environment(\.showTestResults) { isShowingTestResults = true }
        .navigationDestination(isPresented: $isShowingTestResults) {
            TestResultsScreen(viewModel: viewModel)
        }
        // A new activity loads its own route, place and parts.
        .id(shown.id)
    }

    private func changed(_ succeeded: Bool) -> Bool {
        if succeeded { onChange() }
        return succeeded
    }
}
