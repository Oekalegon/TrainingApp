import Combine
import SwiftUI
import TrainingCore

/// The week tab's screen (design doc §2.1, IOS-107): a title that shrinks on scroll, the period's dates and place in the
/// plan, its form card and its workouts under a header per day; swipe-to-navigate between periods, an add button, a
/// menu with "Today", "Select Date" and the calendar's export and import, and pull-to-refresh import.
public struct MicroCycleView: View {
    let viewModel: MicroCycleViewModel
    /// Opens the Athlete tab's Apple Watch synchronisation screen, from the Watch permission banner (MVP2-117, MVP2-123).
    let onShowWatchSettings: () -> Void
    @Environment(\.openURL) private var openURL
    /// Whether the "Select Date" sheet is presented.
    @State private var isShowingDatePicker = false
    /// Whether the "Export Calendar" sheet (MVP2-100) is showing.
    @State private var isShowingCalendarExport = false
    /// Whether the "Import Calendar" sheet (MVP2-103) is showing.
    @State private var isShowingCalendarImport = false
    /// The date picked in the "Select Date" sheet — seeded from `displayedPeriodStart` each time
    /// the sheet opens, so the picker starts near whatever week is currently on screen.
    @State private var pickedDate = Date()
    /// The activity currently shown in the detail sheet, or `nil` when none is presented.
    /// `Activity` is `Identifiable`, so `.sheet(item:)` handles show/dismiss from this alone.
    @State private var selectedActivity: Activity?
    /// The planned activity whose detail sheet is presented (MVP2-38), or `nil` when none is —
    /// `PlannedActivity` is `Identifiable`, so `.sheet(item:)` drives it like `selectedActivity`.
    @State private var selectedPlan: PlannedActivity?
    /// The day the add button (MVP2-15, MVP2-22, IOS-107) opened `AddEntrySheet` on, or `nil` when it isn't
    /// presented — wrapped in `DayAddDate` (`Date` alone isn't `Identifiable`) so `.sheet(item:)` can drive it the same
    /// way `selectedActivity` drives the activity sheet.
    @State private var addingEntryDate: DayAddDate?
    /// Horizontal offset applied to the previous/current/next page `HStack`, on top of its base
    /// "current page centered" position — 0 while idle, tracking the finger during a drag, then
    /// animated to a full page width (commit) or back to 0 (cancel) once the drag ends. Nothing
    /// about `displayedPeriodStart` changes until then: the model only ever advances in
    /// `completeSwipe(goingForward:)`, once the user has actually lifted their finger.
    @State private var dragOffset: CGFloat = 0
    /// Whether the drag in progress has been determined to be a horizontal swipe — decided once,
    /// from the first `onChanged` sample, and used both to gate `dragOffset` updates and to
    /// disable the page's own vertical scrolling for the rest of that gesture (see
    /// `.scrollDisabled(isDraggingHorizontally)` in `periodPage` below), so a horizontal swipe
    /// can't also scroll the page underneath it.
    @State private var isDraggingHorizontally = false
    @State private var hasDeterminedDragDirection = false
    /// `true` from the moment a swipe clears `commitThreshold` until `completeSwipe(goingForward:)`'s
    /// animation and model update both finish. `handleDragChanged`/`handleDragEnded` ignore touches
    /// while this is `true`, so a fast re-swipe can't land mid-animation: overwriting `dragOffset`
    /// directly (as a new drag would) while the previous swipe's `withAnimation` is still running
    /// would visibly stomp it, and the previous swipe's `completion` closure would still fire later
    /// and advance `viewModel` a second, unintended time.
    @State private var isCompletingSwipe = false

    private static let periodChangeAnimation: Animation = .easeInOut(duration: 0.25)
    /// The scroll anchor `periodPage`'s `ScrollViewReader` scrolls back to on a week change — see
    /// that call site's own doc comment for why an explicit `scrollTo` replaced `.id(dates.first)`
    /// forcing a fresh `ScrollView`.
    private static let periodPageTopID = "MicroCycleView.periodPageTop"
    /// Fraction of the page width a drag needs to clear, at release, to commit to the next/
    /// previous week rather than springing back.
    private static let commitThreshold: CGFloat = 0.3

    /// - Parameters:
    ///   - viewModel: The week view's model.
    ///   - onShowWatchSettings: Opens the Athlete tab's Apple Watch synchronisation screen, from the Watch permission banner's button.
    public init(viewModel: MicroCycleViewModel, onShowWatchSettings: @escaping () -> Void = {}) {
        self.viewModel = viewModel
        self.onShowWatchSettings = onShowWatchSettings
    }

    /// `.topBarLeading` doesn't exist on macOS — this view only ever ships on iOS, but
    /// `TrainingAppKit` is built for both iOS and macOS (per `Package.swift`), so `.navigation`
    /// here is unused in practice, just kept for the package to compile on macOS.
    private var leadingToolbarPlacement: ToolbarItemPlacement {
        #if os(iOS)
        .topBarLeading
        #else
        .navigation
        #endif
    }

    public var body: some View {
        NavigationStack {
            Group {
                if viewModel.showsEmptyState {
                    EmptyStateView(isConnecting: viewModel.isRefreshing) {
                        Task { await viewModel.connectHealthData() }
                    }
                    .transition(.opacity)
                } else {
                    periodContent
                }
            }
            // The week view's grey rather than the plain system background, so the
            // cards have something to stand out against.
            .background(microCycleViewBackground.ignoresSafeArea())
            // MVP2-117: an inset rather than an overlay, so the last card can still scroll clear
            // of the banner; at the bottom, so the large title and the week swipe aren't touched.
            .safeAreaInset(edge: .bottom) {
                // One banner at a time (MVP2-146): see ``MicroCycleViewModel/bottomBanner``.
                Group {
                    switch viewModel.bottomBanner {
                    case .connectHealth:
                        HealthConnectBanner(
                            isConnecting: viewModel.isRefreshing,
                            onConnect: { Task { await viewModel.connectHealthData() } },
                            onDismiss: { viewModel.onboarding.dismissHealthBanner() }
                        )
                    case .allowDistance:
                        HealthDistanceBanner(
                            isUpdating: viewModel.isAllowingHealthData || viewModel.isResyncing,
                            onAllow: { Task { await viewModel.allowMoreHealthData() } },
                            onDismiss: { viewModel.onboarding.dismissDistanceBanner() }
                        )
                    case .watchPermission:
                        WatchPermissionBanner(
                            onShowWatchSettings: onShowWatchSettings,
                            onDismiss: { viewModel.dismissWatchPermissionBanner() }
                        )
                    case .iCloud:
                        ICloudUnavailableBanner(
                            onOpenSettings: { SystemSettings.url.map { openURL($0) } },
                            onDismiss: { viewModel.onboarding.dismissICloudBanner() }
                        )
                    case nil:
                        EmptyView()
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            .animation(.default, value: viewModel.bottomBanner)
            // Covers the empty-state -> week-content swap once `showsEmptyState` flips (e.g. after
            // "Connect Health Data" completes, or a first plan is made): that happens asynchronously, well after the button's
            // own `Task` returns, so there's no synchronous call site to wrap in `withAnimation` —
            // animating on the value change itself is the only way to catch it.
            .animation(Self.periodChangeAnimation, value: viewModel.showsEmptyState)
            // The native large title, not a custom header: it shrinks into the toolbar as the page scrolls (IOS-107), and
            // gets the toolbar's own look. The dates and the plan line are page content, so they scroll away.
            .navigationTitle(viewModel.displayedTitle)
            .toolbar {
                ToolbarItem(placement: leadingToolbarPlacement) {
                    Button("Previous \(viewModel.periodNoun)", systemImage: "chevron.left") {
                        viewModel.goToPreviousPeriod()
                    }
                }
                ToolbarItem(placement: leadingToolbarPlacement) {
                    Button("Next \(viewModel.periodNoun)", systemImage: "chevron.right") {
                        viewModel.goToNextPeriod()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Workout or Race", systemImage: "plus") {
                        addingEntryDate = DayAddDate(date: viewModel.addEntryDate())
                    }
                }
                // MVP2-109: one menu rather than four buttons, so the toolbar leaves room for the
                // title to show when the large title collapses.
                ToolbarItem(placement: .primaryAction) {
                    Menu("More Actions", systemImage: "ellipsis") {
                        Button("Today", systemImage: "calendar") {
                            goToToday()
                        }
                        Button("Select Date", systemImage: "calendar.badge.clock") {
                            pickedDate = viewModel.displayedPeriodStart
                            isShowingDatePicker = true
                        }
                        Button("Export Calendar", systemImage: "square.and.arrow.up") {
                            isShowingCalendarExport = true
                        }
                        Button("Import Calendar", systemImage: "square.and.arrow.down") {
                            isShowingCalendarImport = true
                        }
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
                Task { await viewModel.dayChanged() }
            }
            // A plan or race changed from a sheet: the form graph's vertical range counts the half year ahead.
            .task(id: viewModel.fitnessOutlookKey) {
                await viewModel.refreshFitnessHistory()
            }
            .task(id: viewModel.displayedPeriod) {
                await viewModel.load()
                // Cheap once the history scan has run: a check over the loaded activities only.
                await viewModel.checkForMaxHeartRateSuggestion()
            }
            // MVP2-56: a workout held a heart rate above the athlete's max. Raising it moves every
            // zone and training-load score from that day on, so it's never done without asking.
            .alert(
                "New Max Heart Rate?",
                isPresented: Binding(
                    get: { viewModel.maxHeartRateSuggestion != nil },
                    // Dismissal only clears the prompt; the buttons say what the athlete chose.
                    // Each acts on the suggestion it was shown with, so the order SwiftUI runs the
                    // action and this setter in doesn't matter.
                    set: { isPresented in
                        if !isPresented { viewModel.clearMaxHeartRatePrompt() }
                    }
                ),
                presenting: viewModel.maxHeartRateSuggestion
            ) { suggestion in
                Button("Update to \(Int(suggestion.peakBPM)) bpm") {
                    Task { await viewModel.acceptMaxHeartRateSuggestion(suggestion) }
                }
                Button("Not Now", role: .cancel) {
                    viewModel.declineMaxHeartRateSuggestion(suggestion)
                }
            } message: { suggestion in
                Text(viewModel.maxHeartRatePromptMessage(for: suggestion))
            }
            .alert(
                "Couldn't Update Max Heart Rate",
                isPresented: Binding(
                    get: { viewModel.maxHeartRateUpdateFailed },
                    set: { isPresented in
                        if !isPresented { viewModel.acknowledgeMaxHeartRateUpdateFailure() }
                    }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your max heart rate wasn't changed. You'll be asked again.")
            }
            // MVP2-155: a field test measured a new max heart rate or lactate threshold. Like the
            // alert above, it's never applied without asking, and "Keep Current" leaves the old value.
            .alert(
                viewModel.fieldTestResult.map(viewModel.fieldTestPromptTitle(for:)) ?? "",
                isPresented: Binding(
                    get: { viewModel.fieldTestResult != nil },
                    set: { isPresented in
                        if !isPresented { viewModel.clearFieldTestPrompt() }
                    }
                ),
                presenting: viewModel.fieldTestResult
            ) { result in
                Button(viewModel.fieldTestAcceptTitle(for: result)) {
                    Task { await viewModel.acceptFieldTestResult(result) }
                }
                Button("Keep Current", role: .cancel) {
                    viewModel.declineFieldTestResult(result)
                }
            } message: { result in
                Text(viewModel.fieldTestPromptMessage(for: result))
            }
            .alert(
                "Couldn't Update Heart Rate Settings",
                isPresented: Binding(
                    get: { viewModel.fieldTestUpdateFailed },
                    set: { isPresented in
                        if !isPresented { viewModel.acknowledgeFieldTestUpdateFailure() }
                    }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your heart rate settings weren't changed. You'll be asked again.")
            }
            .sheet(item: $selectedActivity) { activity in
                // Its own NavigationStack: a sheet doesn't inherit the presenting view's
                // navigation bar, and ActivityDetailView's .navigationTitle needs one to render
                // into. Dismissal is the standard swipe-down gesture every sheet gets for free --
                // no explicit close button.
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
            .sheet(item: $selectedPlan) { plan in
                PlannedWorkoutDetailSheet(viewModel: viewModel.plannedWorkoutDetailViewModel(for: plan))
            }
            .sheet(isPresented: $isShowingDatePicker) {
                datePickerSheet
            }
            .sheet(isPresented: $isShowingCalendarExport) {
                CalendarExportSheet(viewModel: viewModel.calendarExportViewModel())
            }
            .sheet(isPresented: $isShowingCalendarImport) {
                CalendarImportSheet(viewModel: viewModel.calendarImportViewModel())
            }
            .sheet(item: $addingEntryDate) { entryDate in
                AddEntrySheet(
                    plannedWorkoutViewModel: viewModel.plannedWorkoutSheetViewModel(date: entryDate.date),
                    raceViewModel: viewModel.raceSheetViewModel(date: entryDate.date)
                )
            }
        }
    }

    private var datePickerSheet: some View {
        NavigationStack {
            DatePicker("Date", selection: $pickedDate, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding()
                // Without `.timeZone`, the picker resolves "the selected day" using the device's
                // time zone, which `goToPeriod(containing:)` then reinterprets in the athlete's — a
                // mismatch (e.g. traveling) could silently land on the wrong week for a date near
                // midnight. Without `.calendar`, the graphical grid's rows would start on the
                // device locale's first weekday rather than `AthleteProfile.weekStartsOn`, which
                // `goToPeriod(containing:)` still resolves correctly but would visually disagree
                // with -- e.g. rows starting Sunday while the app's own weeks start Monday.
                .environment(\.timeZone, viewModel.athleteTimeZone)
                .environment(\.calendar, viewModel.athleteCalendar)
                .navigationTitle("Select Date")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            viewModel.goToPeriod(containing: pickedDate)
                            isShowingDatePicker = false
                        }
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            isShowingDatePicker = false
                        }
                    }
                }
        }
        .presentationDetents([.medium])
    }

    /// The pages are a manual three-page carousel (previous/current/next week, each a
    /// real `periodPage`, not a placeholder) rather than `TabView(.page)`: `TabView`'s selection
    /// binding updates — and so, if reacted to directly, `viewModel.displayedPeriodStart` would
    /// have updated — as soon as the drag crosses the halfway point, well before the finger lifts.
    /// That let the model change mid-gesture, which is exactly the unnatural, too-early flip this
    /// was built to avoid. Driving the pages from `dragOffset` directly keeps the model change
    /// (`completeSwipe(goingForward:)`) tied to gesture *end*, with the remaining distance
    /// animating to completion afterward, same as any standard direct-manipulation paging control.
    ///
    /// Only the middle (current) page is ever actually interactive — see `periodPage`'s own doc
    /// comment for why the other two are permanently disabled rather than just during a drag.
    private var periodContent: some View {
        GeometryReader { geometry in
            let pageWidth = geometry.size.width
            let pageHeight = geometry.size.height
            HStack(spacing: 0) {
                periodPage(for: viewModel.periodDates(offsetPeriods: -1), pageHeight: pageHeight, isCurrentPage: false)
                    .frame(width: pageWidth)
                periodPage(for: viewModel.periodDates(offsetPeriods: 0), pageHeight: pageHeight, isCurrentPage: true)
                    .frame(width: pageWidth)
                periodPage(for: viewModel.periodDates(offsetPeriods: 1), pageHeight: pageHeight, isCurrentPage: false)
                    .frame(width: pageWidth)
            }
            // Base position centers the "current" (middle) page; dragOffset then tracks the
            // finger on top of that.
            .offset(x: -pageWidth + dragOffset)
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { value in handleDragChanged(value) }
                    .onEnded { value in handleDragEnded(value, pageWidth: pageWidth) }
            )
        }
    }

    /// One period's scrollable page: the large title collapses as it scrolls, like Mail's message list.
    ///
    /// A plain `ScrollView`/`LazyVStack`, not `List`: the page is cards and headers of its own, and both
    /// `.refreshable` and `.scrollDisabled` (used below) work identically on a `ScrollView`.
    ///
    /// - Parameters:
    ///   - pageHeight: The week view's own visible height (from `periodContent`'s `GeometryReader`) — the content is
    ///     at least this tall, so that a swipe below a short list still changes the period.
    ///   - isCurrentPage: `true` only for the middle (currently displayed) carousel page. The other
    ///     two exist purely so their content is ready to slide into view mid-drag — a real user
    ///     never scrolls them directly, so they're rendered as plain, non-scrolling content rather
    ///     than a second and third `ScrollView`. That's not just an optimization: the system binds
    ///     its large-title collapse tracking to the first `ScrollView` it finds in the hierarchy,
    ///     which — with three side-by-side candidates, only one of which the user can actually
    ///     scroll — is never guaranteed to be the visible one. Keeping exactly one real `ScrollView`
    ///     in the tree at a time is what makes the title reliably track *this* page's scrolling.
    private func periodPage(for dates: [Date], pageHeight: CGFloat, isCurrentPage: Bool) -> some View {
        Group {
            if isCurrentPage {
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        periodPageContent(for: dates, pageHeight: pageHeight)
                            .id(Self.periodPageTopID)
                    }
                    .refreshable {
                        await viewModel.refresh()
                    }
                    // Locked for the duration of a horizontal swipe (see `isDraggingHorizontally`),
                    // so a committed horizontal drag can't also scroll the page underneath it.
                    .scrollDisabled(isDraggingHorizontally)
                    // Explicit scroll-to-top on a period change, not `.id(dates.first)` forcing a fresh `ScrollView`:
                    // tearing it down while `completeSwipe`'s animation was still resolving broke gestures (MVP1-55).
                    .onChange(of: dates.first) { _, _ in
                        // Deferred a tick, not called directly: `periodPageContent`'s own layout for
                        // the new `dates` hasn't necessarily finished by the time this fires in the
                        // same update as the data change, and `scrollTo` acting on the still-stale
                        // geometry silently did nothing.
                        DispatchQueue.main.async {
                            scrollProxy.scrollTo(Self.periodPageTopID, anchor: .top)
                        }
                    }
                }
            } else {
                // No ScrollView: this page is only ever glimpsed mid-drag, so it's pinned to its
                // resting (scrolled-to-top) appearance and clipped to the visible page bounds.
                periodPageContent(for: dates, pageHeight: pageHeight)
                    .frame(height: pageHeight, alignment: .top)
                    .clipped()
            }
        }
        // Same reasoning as `.scrollDisabled` above, for taps: without this, a horizontal swipe that starts on a card
        // still recognizes as a tap on release and opens its detail sheet in addition to paging.
        // `.allowsHitTesting(false)` doesn't help here -- the button's tap gesture already started tracking the touch
        // at touch-down, before `isDraggingHorizontally` flips, so blocking new hit-tests mid-drag doesn't cancel it.
        // `.disabled` does: SwiftUI re-checks `isEnabled` at the moment the tap actually fires (touch-up). The
        // non-current pages are always disabled outright, since they're never meant to be tapped at all.
        .disabled(!isCurrentPage || isDraggingHorizontally)
    }

    /// The content of one period's page: its dates and place in the plan under the title, the form card, and the
    /// workouts under a header per day (IOS-107).
    private func periodPageContent(for dates: [Date], pageHeight: CGFloat) -> some View {
        let periodStart = dates.first ?? viewModel.displayedPeriodStart
        let days = viewModel.workoutDays(for: periodStart)
        return LazyVStack(alignment: .leading, spacing: 0) {
            periodHeader(periodStart: periodStart)
                .padding(.bottom, 16)
            FormCardView(card: viewModel.formCard(for: periodStart))
                .padding(.bottom, 24)
            Text("Workouts")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 12)
            ForEach(days) { day in
                DayActivitiesSection(
                    day: day,
                    isToday: viewModel.isToday(day.date),
                    activityCard: { viewModel.activityCardContent(for: $0) },
                    plannedCard: { viewModel.plannedCardContent(for: $0) },
                    timeZone: viewModel.athleteTimeZone,
                    onSelectActivity: { selectedActivity = $0 },
                    onSelectPlan: { selectedPlan = $0 }
                )
            }
            // Not while the period is still loading, when there is no telling.
            if days.isEmpty, viewModel.isLoaded(viewModel.period(startingAt: periodStart)) {
                Text("No workouts")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
        }
        .padding(.horizontal)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, minHeight: pageHeight, alignment: .top)
        // The empty space under a short list takes the period swipe too.
        .contentShape(Rectangle())
    }

    /// The dates of a period, and for a planned micro-cycle its place in the plan (``CycleContext/planLine``).
    private func periodHeader(periodStart: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(viewModel.periodDateRangeDescription(for: periodStart))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            if let context = viewModel.cycleContext(for: periodStart) {
                Text(context.planLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(context.spokenPlanLine)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func handleDragChanged(_ value: DragGesture.Value) {
        guard !isCompletingSwipe else { return }
        if !hasDeterminedDragDirection {
            hasDeterminedDragDirection = true
            isDraggingHorizontally = abs(value.translation.width) > abs(value.translation.height)
        }
        guard isDraggingHorizontally else { return }
        dragOffset = value.translation.width
    }

    private func handleDragEnded(_ value: DragGesture.Value, pageWidth: CGFloat) {
        defer {
            hasDeterminedDragDirection = false
            isDraggingHorizontally = false
        }
        guard !isCompletingSwipe, isDraggingHorizontally else { return }

        if value.translation.width < -pageWidth * Self.commitThreshold {
            completeSwipe(goingForward: true, pageWidth: pageWidth)
        } else if value.translation.width > pageWidth * Self.commitThreshold {
            completeSwipe(goingForward: false, pageWidth: pageWidth)
        } else {
            // Didn't clear the threshold -- spring back to the current week rather than committing.
            withAnimation(Self.periodChangeAnimation) {
                dragOffset = 0
            }
        }
    }

    /// Finishes a swipe that cleared `commitThreshold`: animates `dragOffset` the rest of the way
    /// to fully reveal the next/previous page, then — once that's done — advances `viewModel` and
    /// resets `dragOffset` to 0 in the same (non-animated) beat. That reset is invisible: the
    /// three pages immediately recompute from the new `displayedPeriodStart`, and the page that was
    /// just fully shown (e.g. "next") is now, by definition, the same content the "current" slot
    /// recomputes to — so nothing visibly moves a second time.
    ///
    /// No preloading here (MVP1-32): the target period's page is already complete by the time this runs, because
    /// `load(asOf:)` fetches every immediate neighbor of `displayedPeriodStart`
    /// (`MicroCycleViewModel.screenRange(asOf:)`) whenever that last changed. An earlier revision awaited an explicit preload here
    /// before flipping, which fixed the same symptom but added a store round-trip's worth of
    /// latency to every swipe and, worse, raced with a concurrent navigation with no serialization
    /// between the two.
    private func completeSwipe(goingForward: Bool, pageWidth: CGFloat) {
        isCompletingSwipe = true
        withAnimation(Self.periodChangeAnimation) {
            dragOffset = goingForward ? -pageWidth : pageWidth
        } completion: {
            dragOffset = 0
            if goingForward {
                viewModel.goToNextPeriod()
            } else {
                viewModel.goToPreviousPeriod()
            }
            isCompletingSwipe = false
        }
    }

    /// Jumps to the period containing today. No drag and no natural left/right direction (today could be either side
    /// of the displayed period) to page toward, so this just updates `displayedPeriodStart` directly. Deliberately not
    /// wrapped in `withAnimation`, same as the toolbar's Previous/Next Week buttons and "Select Date": an animated
    /// change makes the form graph's marks slide in from the old window, as if the data were still arriving.
    private func goToToday() {
        viewModel.goToToday()
    }
}

/// `MicroCycleView.addingEntryDate`'s value (MVP2-15, MVP2-22) — just wraps a `Date` so `.sheet(item:)`
/// can drive presentation the way it does for `selectedActivity`.
struct DayAddDate: Identifiable, Hashable {
    let id = UUID()
    let date: Date
}
