import SwiftUI
import TrainingCore

/// Puts the Edit screen up for each new activity (IOS-146), once the app has loaded and the introduction is gone.
struct NewActivityPresentation: ViewModifier {
    let viewModel: MicroCycleViewModel
    @State private var prompt: NewActivityPrompt
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.activityRouteSource) private var routeSource

    init(viewModel: MicroCycleViewModel) {
        self.viewModel = viewModel
        _prompt = State(initialValue: NewActivityPrompt(model: viewModel.model))
    }

    private var isReady: Bool {
        !viewModel.onboarding.showsOnboarding && scenePhase == .active
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isReady, initial: true) { _, _ in check() }
            .onChange(of: viewModel.isRefreshing) { _, _ in check() }
            .onReceive(NotificationCenter.default.publisher(for: .trainingAppDidImportWorkouts)) { _ in check() }
            .sheet(item: $prompt.request, onDismiss: { Task { await prompt.advance() } }) { request in
                sheet(for: request)
                    .id(request.id)
                    .onAppear { prompt.shown(request) }
            }
    }

    private func check() {
        guard isReady, !viewModel.isRefreshing else { return }
        Task {
            // The sheet needs the plans and shoes, which the Dashboard doesn't load.
            if !viewModel.onboarding.isLoaded { await viewModel.load() }
            // Only the load tells whether the introduction is due.
            guard !viewModel.onboarding.showsOnboarding else { return }
            await prompt.check()
        }
    }

    private func sheet(for request: NewActivityPrompt.Request) -> some View {
        let activity = request.activity
        return ActivityEditSheet(
            edit: ActivityEdit(activity, tags: viewModel.model.tags(for: activity)),
            defaultTitle: viewModel.defaultActivityTitle(for: activity),
            loadOwnTags: { await viewModel.ownActivityTags() },
            shoes: viewModel.model.shoes,
            onSave: { await viewModel.editActivity(activity, with: $0) != nil },
            new: ActivityEditSheet.New(
                title: request.title, summary: summary(of: activity),
                skipAll: request.position < request.total ? { Task { await prompt.skipAll() } } : nil),
            loadMap: {
                let parts = await viewModel.joinedComponents(of: activity)
                return await routeSource?.map(activityID: activity.id, parts: parts.map(\.id))
            })
    }

    /// "Wed 25 Nov at 16:21 · 5.2 km · 42:10", to tell which activity is asked about.
    private func summary(of activity: Activity) -> String {
        var style = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        style.timeZone = viewModel.athleteTimeZone
        let distance = activity.distanceMeters.flatMap { $0 > 0 ? WorkoutBlockCard.distanceText($0, in: .deviceDefault) : nil }
        return [activity.start.formatted(style), distance, ActivityDetailViewModel.timeText(activity.duration)]
            .compactMap(\.self).joined(separator: " · ")
    }
}
