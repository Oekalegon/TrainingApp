import SwiftUI
import TrainingCore
#if canImport(UIKit)
import UIKit
#endif

/// Puts the Edit screen up for each new activity (IOS-146), once the app has loaded and the introduction is gone.
struct NewActivityPresentation: ViewModifier {
    let viewModel: MicroCycleViewModel
    @State private var prompt: NewActivityPrompt
    /// The sheet that is up. It follows ``NewActivityPrompt/request``, once nothing else is presented.
    @State private var presented: Presented?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.activityRouteSource) private var routeSource

    private struct Presented: Identifiable {
        let request: NewActivityPrompt.Request
        /// Read before the sheet opens, so the form doesn't move under a finger.
        let map: RouteMapViewModel?
        var id: UUID { request.id }
    }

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
            .task(id: prompt.request?.id) { await present() }
            .sheet(item: $presented, onDismiss: {
                prompt.request = nil
                Task { await prompt.advance() }
            }) { item in
                sheet(for: item)
                    .id(item.id)
                    .onAppear { prompt.shown(item.request) }
            }
    }

    /// Puts the sheet for the waiting request up, or takes it down. SwiftUI shows one sheet at a time and may drop
    /// a second one, so this waits for another sheet or alert (the Mac upload's question, say) to close.
    private func present() async {
        guard let request = prompt.request else {
            presented = nil
            return
        }
        let activity = request.activity
        let parts = await viewModel.joinedComponents(of: activity)
        let map = await routeSource?.map(activityID: activity.id, parts: parts.map(\.id))
        while isSomethingPresented {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
        presented = Presented(request: request, map: map)
    }

    private var isSomethingPresented: Bool {
        #if canImport(UIKit)
        UIApplication.shared.connectedScenes
            .contains { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController != nil }
        #else
        false
        #endif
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

    private func sheet(for item: Presented) -> some View {
        let request = item.request
        let activity = request.activity
        return ActivityEditSheet(
            edit: ActivityEdit(activity, tags: viewModel.model.tags(for: activity)),
            defaultTitle: viewModel.defaultActivityTitle(for: activity),
            loadOwnTags: { await viewModel.ownActivityTags() },
            shoes: viewModel.model.shoes,
            onSave: { await viewModel.editActivity(activity, with: $0) != nil },
            new: ActivityEditSheet.New(
                title: request.title,
                summary: NewActivityPrompt.summary(
                    of: activity, timeZone: viewModel.athleteTimeZone, distanceSystem: .deviceDefault),
                skipAll: request.position < request.total ? { Task { await prompt.skipAll() } } : nil),
            activityID: activity.id,
            savedMapType: activity.mapType,
            startedAtNight: Daylight.isNight(
                at: activity.start, bounds: activity.geographicBounds, timeZone: viewModel.athleteTimeZone),
            hasRoute: item.map != nil,
            loadMap: { item.map })
    }
}
