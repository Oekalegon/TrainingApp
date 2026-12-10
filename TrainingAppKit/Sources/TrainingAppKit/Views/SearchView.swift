import SwiftUI
import TrainingCore

/// The search results (MVP2-21, design doc §2.5): instant results across workout templates, planned
/// workouts and activities as the athlete types in the search field. `AppTabView` attaches the field to the Calendar tab
/// and lays this view over it while it is in use (MVP2-145); the Workout Library has a field of its own, where this view
/// replaces the list (IOS-114, ``Presentation/embedded(onSelectTemplate:)``). A template pushes its library detail; a
/// planned workout and an activity push their detail, as on the week view, once
/// ``SearchViewModel`` has loaded the week view's model around the result's day.
struct SearchView: View {
    let viewModel: SearchViewModel
    /// Builds the planned-workout and activity detail screens and runs their actions, exactly as the
    /// week view does, so a result's detail behaves like its card's. Passed whole rather than as
    /// closures (unlike `MoreView`) because both screens need it.
    let microCycleViewModel: MicroCycleViewModel
    let query: String
    /// Where the results are shown.
    var presentation = Presentation.standalone

    /// Where the results stand, which decides how a template result opens. One value, so that a screen can't say it
    /// embeds the results without also saying how a template is opened.
    enum Presentation {
        /// Over a tab, in a navigation stack of their own with a title and a destination for a template's detail (the
        /// Calendar tab's, MVP2-145).
        case standalone
        /// In the screen of a navigation stack that exists (the Workout Library's, IOS-114): no stack, title or destination
        /// of their own. A template row calls `onSelectTemplate` with the template's id and the screen pushes the detail
        /// itself, since a `NavigationLink` in the results did not push while the search field was in use (the cause is
        /// unknown, so this is a workaround).
        case embedded(onSelectTemplate: (UUID) -> Void)
    }

    @State private var selectedPlan: PlannedActivity?
    @State private var selectedActivity: Activity?
    /// Whether the results were loaded since they appeared. The view is made anew each time the search field is used.
    @State private var hasLoaded = false

    private static let measurementFormat = Measurement<UnitLength>.FormatStyle.measurement(width: .abbreviated)

    var body: some View {
        if case .embedded = presentation {
            list
        } else {
            NavigationStack {
                list
                    .navigationTitle("Search")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .navigationDestination(for: TemplateRoute.self) { route in
                        WorkoutTemplateDetailView(viewModel: viewModel.library, templateID: route.id)
                    }
            }
        }
    }

    private var list: some View {
        let results = viewModel.results(for: query)
        return List {
                if let loadError = viewModel.loadError {
                    Text(loadError)
                        .foregroundStyle(.secondary)
                }
                if !results.templates.isEmpty {
                    Section("Workout Templates") {
                        ForEach(results.templates) { entry in
                            if case .embedded(let onSelectTemplate) = presentation {
                                Button { onSelectTemplate(entry.id) } label: {
                                    HStack {
                                        WorkoutTemplateRow(entry: entry)
                                        Image(systemName: "chevron.right")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                            .accessibilityHidden(true)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                // As the list's own rows, which are links.
                                .accessibilityAddTraits(.isLink)
                            } else {
                                NavigationLink(value: TemplateRoute(id: entry.id)) {
                                    WorkoutTemplateRow(entry: entry)
                                }
                            }
                        }
                    }
                }
                if !results.plans.isEmpty {
                    Section("Planned Workouts") {
                        ForEach(results.plans) { result in
                            Button {
                                Task {
                                    if let plan = await viewModel.open(result) { selectedPlan = plan }
                                }
                            } label: {
                                ResultRow(
                                    symbolName: result.sport?.symbolName ?? "calendar",
                                    title: result.name,
                                    subtitle: planSubtitle(result)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(viewModel.isOpening)
                        }
                    }
                }
                if !results.activities.isEmpty {
                    Section("Activities") {
                        ForEach(results.activities) { result in
                            Button {
                                Task {
                                    if let activity = await viewModel.openActivity(id: result.id) {
                                        selectedActivity = activity
                                    }
                                }
                            } label: {
                                ResultRow(
                                    symbolName: result.sport.symbolName,
                                    title: result.title ?? result.planName ?? result.sport.displayName,
                                    subtitle: activitySubtitle(result)
                                )
                            }
                            .buttonStyle(.plain)
                            .disabled(viewModel.isOpening)
                        }
                    }
                }
            }
            .overlay {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    ContentUnavailableView(
                        "Search",
                        systemImage: "magnifyingglass",
                        description: Text("Find workout templates, planned workouts and activities.")
                    )
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            // Each time the results appear (the search field is used), so plans and activities added since are found.
            // Once only: coming back from a pushed result makes the list appear again, and a reload reads every plan
            // and activity; a change made there reloads through `reloadIfChanged()` below.
            .task {
                guard !hasLoaded else { return }
                hasLoaded = true
                await viewModel.reload()
            }
            // Pushed, as on the week view (IOS-117). Coming back after a change reloads, so an edited or
            // deleted plan or activity shows that way in the results afterwards.
            .navigationDestination(item: $selectedPlan) { plan in
                PlannedWorkoutDetailScreen(viewModel: planDetailViewModel(for: plan))
            }
            .navigationDestination(item: $selectedActivity) { activity in
                // Every action that can change the results marks them for a reload.
                ObservedContent {
                    ActivityDetailView(
                        viewModel: microCycleViewModel.activityDetailViewModel(for: activity),
                        onResolveOverlap: { id in
                            await microCycleViewModel.resolveOverlap(deleting: id)
                            viewModel.markChanged()
                        },
                        onDelete: {
                            await microCycleViewModel.deleteActivity(activity)
                            viewModel.markChanged()
                        },
                        onJoin: { other in
                            let joined = await microCycleViewModel.joinActivities(activity, with: other)
                            if joined { viewModel.markChanged() }
                            return joined
                        },
                        onUnjoin: {
                            let unjoined = await microCycleViewModel.unjoinActivity(activity)
                            if unjoined { viewModel.markChanged() }
                            return unjoined
                        },
                        loadComponents: { await microCycleViewModel.joinedComponents(of: activity) },
                        onLinkPlan: {
                            let linked = await microCycleViewModel.linkActivity(activity, toPlan: $0)
                            if linked { viewModel.markChanged() }
                            return linked
                        },
                        onUnlinkPlan: {
                            let unlinked = await microCycleViewModel.unlinkActivity(activity)
                            if unlinked { viewModel.markChanged() }
                            return unlinked
                        },
                        onEdit: { edit in
                            guard await microCycleViewModel.editActivity(activity, with: edit) != nil else { return false }
                            viewModel.markChanged()
                            return true
                        }
                    )
                }
            }
            .onChange(of: selectedPlan == nil && selectedActivity == nil) { _, isBack in
                if isBack { Task { await viewModel.reloadIfChanged() } }
            }
            .alert(
                "Couldn't Open Activity",
                isPresented: Binding(
                    get: { viewModel.activityError != nil },
                    set: { if !$0 { viewModel.clearActivityError() } }
                ),
                presenting: viewModel.activityError
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message)
            }
    }

    /// The plan detail's view model, as the week view builds it, also marking the results for a
    /// reload when the plan is edited or deleted.
    private func planDetailViewModel(for plan: PlannedActivity) -> PlannedWorkoutDetailViewModel {
        let detail = microCycleViewModel.plannedWorkoutDetailViewModel(for: plan)
        let syncWatch = detail.onPlansChanged
        detail.onPlansChanged = { [viewModel] in
            syncWatch?()
            viewModel.markChanged()
        }
        return detail
    }

    private func planSubtitle(_ result: SearchViewModel.PlanResult) -> String {
        switch viewModel.status(of: result) {
        case .upcoming: dateText(result.plan.date)
        case .done: dateText(result.plan.date) + " · Done"
        case .missed: dateText(result.plan.date) + " · Missed"
        }
    }

    private func dateText(_ date: Date) -> String {
        var format = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()
        format.timeZone = viewModel.timeZone
        return date.formatted(format)
    }

    private func activitySubtitle(_ result: SearchViewModel.ActivityResult) -> String {
        var parts = [dateText(result.start), Duration.seconds(result.duration).formatted(.time(pattern: .hourMinuteSecond))]
        if let meters = result.distanceMeters, result.sport.isEndurance {
            parts.append(Measurement(value: meters, unit: UnitLength.meters).formatted(Self.measurementFormat))
        }
        return parts.joined(separator: " · ")
    }
}

/// A planned-workout or activity result: sport symbol, title and a secondary line.
private struct ResultRow: View {
    let symbolName: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName)
                .font(.title3)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }
}
