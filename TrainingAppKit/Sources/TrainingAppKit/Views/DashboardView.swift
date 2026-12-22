import SwiftUI
import TrainingCore

/// The Dashboard tab (IOS-109, see `docs/design/ios-redesign.md`): the first tab, which the app opens on. It shows the
/// current plan and the form card (IOS-110); the next workout, the latest activities and the first race follow
/// (IOS-111). At the bottom, the week screen's banner, if any (IOS-116).
struct DashboardView: View {
    let viewModel: MicroCycleViewModel
    /// Opens the More tab's Apple Watch synchronisation screen, from the Watch permission banner.
    let onShowWatchSettings: () -> Void
    /// An activity to push, from a tapped new-workout notification (IOS-174); set back to `nil` once pushed.
    var openedActivity: Binding<Activity?> = .constant(nil)
    @State private var planState = CurrentPlanState.loading
    /// What the lower cards list; `nil` until it has been read once, so that "nothing planned" isn't shown meanwhile. A
    /// failed read leaves what was there.
    /// The micro-cycle whose time in zone and values per day are shown, after a tap on the form graph (IOS-108).
    @State private var formDetails: FormDetailsRoute?
    @State private var content: DashboardContent?
    /// Whether the last read failed with nothing to show yet.
    @State private var contentFailed = false
    /// Bumped when something the lists show may have changed: a sheet closed (an activity deleted, a plan edited) or
    /// workouts were imported.
    @State private var refreshes = 0
    @State private var selectedActivity: Activity?
    @State private var selectedPlan: PlannedActivity?
    /// The day the cards are of; moves on when a new day begins, as on the week screen.
    @State private var today = Date.now

    /// What the cards are loaded for: again when the day, or the plans and races, change (``fitnessOutlookKey``).
    private struct LoadKey: Hashable {
        let today: Date
        let outlook: Int
        let refreshes: Int
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let content { nextWorkout(content) }
                    CurrentPlanCardView(state: planState)
                    FormCardView(
                        card: viewModel.formCard(for: viewModel.period(containing: today).start, asOf: today, includesTotals: false),
                        showsTotals: false,
                        onSelect: { formDetails = FormDetailsRoute(periodStart: viewModel.period(containing: today).start) }
                    )
                    if let content {
                        latestAndRace(content)
                    } else if contentFailed {
                        emptyText("The workouts and the race couldn't be loaded.")
                    }
                }
                .padding()
            }
            .navigationTitle("Dashboard")
            // The same banner as the week screen's (IOS-116), so the first tab shows what Health or iCloud needs. With
            // no empty state of its own, it asks Health to be connected even before there are plans.
            .bottomBanner(viewModel, showsCalendar: true, onShowWatchSettings: onShowWatchSettings)
            .sheet(item: $formDetails) { FormDetailsSheet(viewModel: viewModel, route: $0) }
            // Pushed, not a sheet (IOS-117). Coming back reloads, so an edit or a delete shows.
            .navigationDestination(item: $selectedActivity) { ActivityDetailScreen(viewModel: viewModel, activity: $0) }
            .navigationDestination(item: $selectedPlan) { PlannedWorkoutDetailScreen(viewModel: viewModel.plannedWorkoutDetailViewModel(for: $0, asOf: today)) }
            .onChange(of: selectedActivity == nil && selectedPlan == nil) { _, isBack in
                if isBack { refreshes += 1 }
            }
            .onReceive(NotificationCenter.default.publisher(for: .trainingAppDidImportWorkouts)) { _ in refreshes += 1 }
            .onChange(of: openedActivity.wrappedValue, initial: true) { _, activity in
                guard let activity else { return }
                selectedPlan = nil
                selectedActivity = activity
                openedActivity.wrappedValue = nil
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
                today = .now
            }
            // Also each time the tab is shown: the form graph reads today's days, which the week screen may not have
            // loaded. The plan is read meanwhile.
            .task(id: LoadKey(today: today, outlook: viewModel.fitnessOutlookKey, refreshes: refreshes)) {
                async let state = viewModel.currentPlanState(after: planState, asOf: today)
                // Loads the form card's days too, so that the graph's own load finds them there.
                // A failed read keeps what was shown.
                do {
                    content = try await viewModel.dashboardContent(asOf: today)
                    contentFailed = false
                } catch {
                    contentFailed = content == nil
                }
                await viewModel.loadFormGraph(asOf: today)
                planState = await state
            }
        }
    }

    /// The next workout, the first card: what the athlete opens the app to see. Under its heading, with a line saying so
    /// when there is none.
    private func nextWorkout(_ content: DashboardContent) -> some View {
        section("Next Workout") {
            if let plan = content.nextPlan {
                WorkoutCard(model: .planned(viewModel.plannedCardContent(for: plan, asOf: today)), onSelect: { selectedPlan = plan })
            } else {
                emptyText("Nothing planned in the next \(DashboardContent.daysAhead) days.")
            }
        }
    }

    /// The latest activities and the first race, each under its heading, with a line saying so when there is none.
    @ViewBuilder
    private func latestAndRace(_ content: DashboardContent) -> some View {
        section("Latest Activities") {
            if content.activities.isEmpty {
                emptyText("No activities yet.")
            }
            ForEach(content.activities) { activity in
                WorkoutCard(
                    model: .done(activity, content: viewModel.activityCardContent(for: activity), timeZone: viewModel.athleteTimeZone),
                    onSelect: { selectedActivity = activity }
                )
            }
        }
        section("Next Race") {
            if let race = content.race {
                DashboardRaceCardView(race: race, today: today, timeZone: viewModel.athleteTimeZone)
            } else {
                emptyText("No race planned.")
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .appFont(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
