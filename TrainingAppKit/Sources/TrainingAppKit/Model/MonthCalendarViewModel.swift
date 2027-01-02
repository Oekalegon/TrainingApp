import Foundation
import Observation
import TrainingCore

/// The Mac's monthly calendar (MAC-101, `docs/design/mac-app.md`): the weeks of one month, what is on
/// each day, the weekly totals, and moving a planned workout to another day.
@Observable
@MainActor
public final class MonthCalendarViewModel {
    /// How a day's entry stands.
    public enum Status: Equatable, Sendable {
        /// Planned for today or later.
        case planned
        /// Its day passed without a completed workout.
        case missed
        /// Linked to a completed workout this device doesn't have: the link syncs through iCloud, the
        /// workout only arrives with an upload from the iPhone.
        case doneNotUploaded
        /// A completed workout this device has, with or without a plan.
        case completed
    }

    /// One workout on a day.
    public struct Entry: Identifiable, Equatable, Sendable {
        /// The plan's id, or the activity's for a completed workout.
        public let id: UUID
        /// The planned workout behind the entry; `nil` for a completed workout without a plan.
        public let planID: UUID?
        public let status: Status
        public let title: String
        public let symbolName: String
        /// Seconds, planned or done; `nil` when the plan's workout is gone.
        public let duration: TimeInterval?
        public let distanceMeters: Double?
        /// Whether ``duration`` or ``distanceMeters`` is a forecast, which VoiceOver says (MVP2-8).
        public let isEstimated: Bool
        /// The colour of the card's badge (IOS-101); `nil` draws it grey.
        public internal(set) var intensity: IntensityAssessment? = nil
        /// When a completed workout started; `nil` for a plan.
        public internal(set) var start: Date? = nil
        /// Meters climbed in a completed workout, only when significant: more than 50 m.
        public internal(set) var climbMeters: Double? = nil
        /// The training load (TRIMP): a completed workout's, or what a plan expects. `nil` when it can't be told,
        /// and on a missed plan, which never became load.
        public internal(set) var load: Double? = nil
        /// Whether ``load`` is an estimate (MVP2-8).
        public internal(set) var isLoadEstimated = false
        /// What the plan a completed workout is linked to expected.
        public internal(set) var planned: Expectation? = nil
        /// Only a plan that isn't linked to a completed workout can be moved.
        public var isMovable: Bool { status == .planned || status == .missed }
        /// Anything with a plan behind it can be dragged: to move it, or to plan it again.
        public var isDraggable: Bool { planID != nil }
    }

    /// What a plan expected of the workout that completed it.
    public struct Expectation: Equatable, Sendable {
        public let duration: TimeInterval?
        public let distanceMeters: Double?
        public let load: Double?
        /// Whether each is an estimate rather than what the workout or the athlete set, which VoiceOver says
        /// (MVP2-8).
        public let isDurationEstimated: Bool
        public let isDistanceEstimated: Bool
        public let isLoadEstimated: Bool
    }

    /// One day of the grid.
    public struct Day: Identifiable, Equatable, Sendable {
        /// The day's start in the athlete's time zone.
        public let date: Date
        /// `false` for the days of the neighbouring months that fill the first and last week.
        public let isInMonth: Bool
        public let isToday: Bool
        public let entries: [Entry]
        /// The day's races, the most important first.
        public let races: [Race]
        public var id: Date { date }
    }

    /// The totals of a number of entries.
    public struct Totals: Equatable, Sendable {
        public var count = 0
        public var duration: TimeInterval = 0
        public var distanceMeters: Double = 0
        /// Whether any of what was added is a forecast, which VoiceOver says (MVP2-8).
        public var isEstimated = false

        mutating func add(_ entry: Entry) {
            add(duration: entry.duration, distanceMeters: entry.distanceMeters, isEstimated: entry.isEstimated)
        }

        mutating func add(duration: TimeInterval?, distanceMeters: Double?, isEstimated: Bool) {
            count += 1
            self.isEstimated = self.isEstimated || isEstimated
            self.duration += duration ?? 0
            self.distanceMeters += distanceMeters ?? 0
        }
    }

    /// One week of the grid with its totals.
    public struct Week: Identifiable, Equatable, Sendable {
        public let days: [Day]
        /// What is still to do. Missed workouts don't count.
        public let planned: Totals
        /// What was done, from the completed workouts this device has.
        public let completed: Totals
        /// Plans done whose workout hasn't been uploaded; they count in neither total.
        public let notUploadedCount: Int
        /// The parts of the micro-cycles of the plan in use that lie in the week (MAC-106).
        public var cycles: [CycleSegment] = []
        /// Whether ``completed`` is known to lack something.
        public var isIncomplete: Bool { notUploadedCount > 0 }
        public var id: Date { days[0].date }
    }

    /// What dropping a dragged workout on a day does.
    public enum DropAction: Equatable, Sendable {
        /// The plan gets another day.
        case move
        /// A new plan with the same workout is added; the dragged one stays.
        case copy
    }

    public let model: TrainingModel
    /// What the cards' intensities and loads were computed from: scoring a workout walks its heart-rate samples,
    /// and the grid is read on every redraw.
    @ObservationIgnored var cardCaches = CardCaches()
    /// What the cards' planned loads are estimated with: the refined estimator the graphs and the inspector use,
    /// so that one plan doesn't show two loads. Replaced when the graphs are made.
    var cardEstimator: any PlannedLoadEstimator = TRIMPPlanEstimator()
    /// Counts the changes of the references ``cardEstimator`` is refined with.
    @ObservationIgnored var cardEstimatorGeneration = 0
    /// The completed workouts this device has that plans point at, wherever in time they were done: their
    /// plans aren't "not yet uploaded".
    var uploaded: Set<UUID> = []
    /// What the graphs above the calendar show; `nil` before the first load.
    var graph: FitnessGraph?
    /// Counts the reads of the stores, so that the inspector reads its workout again after one.
    var revision = 0
    /// The ``Entry/id`` of the workout selected in the calendar, whose details the inspector shows.
    public private(set) var selectedEntryID: UUID?
    /// The days selected in the calendar, each at its start (MAC-111); never together with another
    /// selection.
    var selectedDays: Set<Date> = []
    /// The days clicked last without Shift: where a Shift-click's range starts.
    @ObservationIgnored var dayAnchor: ClosedRange<Date>?
    /// Counts the requests to see something in the inspector, so that selecting the selected workout again
    /// still brings it up.
    public private(set) var inspectorRequests = 0
    /// The editor of the plan shown in the inspector; `nil` when none is.
    var planEdit: PlanEdit?
    /// The day a workout is being chosen for in the inspector; `nil` when none is.
    var planningDay: Date?
    /// Whether a new plan is being stored: another one isn't started meanwhile.
    var isCreating = false
    /// The time an undo or redo is made at, which can be long after the change it takes back.
    @ObservationIgnored var now: @MainActor () -> Date = { .now }
    /// Where changes to the plans are registered to be undone: the window's.
    @ObservationIgnored weak var undoManager: UndoManager?
    /// Ends when the last change asked for has: changes run one after another.
    @ObservationIgnored var lastChange: Task<Void, Never>?
    /// The workouts that can be planned, for the library beside the calendar. Nothing planned from it goes
    /// to the Watch.
    let library: WorkoutLibraryViewModel
    /// The estimator the library's expected loads come from, refined with it.
    let libraryEstimate: LibraryEstimate
    /// The library's workout selected for the inspector; never together with ``selectedEntryID``.
    var selectedTemplateID: UUID?
    /// The workout builder that is open; `nil` when none is.
    var templateEditor: WorkoutTemplateEditorViewModel?
    /// The workout of the athlete's own whose deletion awaits confirmation.
    var templateToDelete: WorkoutLibraryViewModel.Entry?
    /// Every race, in date order, and every goal, by name (MAC-105).
    var allRaces: [Race] = []
    var allGoals: [Goal] = []
    /// The race or goal selected for the inspector; never together with another selection.
    var selectedRaceID: UUID?
    var selectedGoalID: UUID?
    /// The editors of the race and goal shown in the inspector.
    var raceEdit: RaceEdit?
    var goalEdit: GoalEdit?
    /// The race or goal just made, or the training plan to be renamed, whose name the inspector puts the
    /// cursor in.
    var newItemID: UUID?
    /// The training plans and their statuses, for the Plans side and the plan inspector (MAC-106).
    let seasonPlans: PlansViewModel
    /// The training plan whose cycles the Plans side shows, and those cycles.
    var shownPlanID: UUID?
    var seasonCycles: [TrainingCycle] = []
    /// The plan ``seasonCycles`` were read for, which lags behind ``shownPlanID`` while they are read.
    var seasonCyclesPlanID: UUID?
    /// The planned and completed workouts in the days of those cycles.
    var seasonWork: [CycleWork] = []
    /// Set by a selection made in the sidebar, which keeps the keyboard for its own list.
    @ObservationIgnored var keepsSidebarFocus = false
    /// The training plan or cycle selected for the inspector; never together with another selection.
    var selectedPlanID: UUID?
    var selectedCycleID: UUID?
    /// The course selected in the Courses side for the inspector (IOS-159); never together with another selection.
    var selectedCourseID: UUID?
    /// A done workout was copied whose route could be the copy's course (IOS-164): asked once the copy is made.
    var routeCourseQuestion: RouteCourseQuestion?
    /// The course whose deletion awaits confirmation.
    var courseToDelete: CourseSummary?
    /// The courses, added from GPX files, renamed and deleted (IOS-159), as on the iPhone.
    let courses: CoursesViewModel
    /// The editor of the cycle shown in the inspector.
    var cycleEdit: CycleEdit?
    /// The training plan whose archiving awaits confirmation.
    var planToArchive: PlansViewModel.Entry?
    /// The training plan whose deletion awaits confirmation.
    var planToDelete: PlansViewModel.Entry?
    /// What is wrong with what is planned, in date order (MAC-109); `nil` until the first check.
    var planIssues: [PlanIssue]?
    /// How many completed workouts the last check lacked.
    var issueNotUploadedCount = 0
    /// Why the last check failed.
    var issueFailure: String?
    /// The issue picked in the sidebar, whose days the calendar marks.
    var selectedIssueID: PlanIssue.ID?
    /// Counts the checks, so that an overtaken one doesn't report.
    @ObservationIgnored var issueGeneration = 0
    /// The first day of the month shown.
    public private(set) var month: Date
    /// Why the last load or move failed.
    public var errorMessage: String?

    /// The pieces of a joined workout, as the iPhone sent them (APP-78): the Mac has no pieces of its own.
    @ObservationIgnored var joinedParts: @Sendable (UUID) async -> [JoinedPart] = { _ in [] }

    /// How many iCloud imports have finished, as the session counts them from before the stores were opened.
    @ObservationIgnored var finishedImports: @MainActor () -> Int = { 0 }
    /// ``finishedImports`` when the stores were last read.
    @ObservationIgnored private var readImports = 0

    /// Whether iCloud brought changes in since the stores were last read, also before this calendar was on screen.
    var hasUnreadImports: Bool { finishedImports() != readImports }

    public init(model: TrainingModel, today: Date = .now) {
        self.model = model
        let estimate = LibraryEstimate()
        self.libraryEstimate = estimate
        self.library = WorkoutLibraryViewModel(model: model, estimator: { estimate.estimator }, scheduler: { nil })
        self.seasonPlans = PlansViewModel(model: model, estimator: { estimate.estimator })
        self.courses = CoursesViewModel(model: model)
        let calendar = MicroCycleViewModel.calendar(for: model.athlete)
        self.month = Self.monthStart(containing: today, calendar: calendar)
        // A plan activated, archived, copied or deleted changes what the calendar holds.
        seasonPlans.onPlansChanged = { [weak self] in await self?.load() }
    }

    /// The athlete's calendar.
    public var calendar: Calendar { MicroCycleViewModel.calendar(for: model.athlete) }

    /// "December 2026".
    public var title: String {
        month.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).month(.wide).year())
    }

    /// The column headings, from the athlete's first day of the week.
    public var weekdaySymbols: [String] {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    // MARK: - Loading and navigating

    /// Fetches the shown month from the stores. Also how changes from iCloud are picked up.
    public func load(asOf today: Date = .now) async {
        // The month can change while a load is under way: go on until the loaded one is the shown one.
        var loaded: Date?
        while loaded != month {
            loaded = month
            do {
                // Taken before the read, so an import that ends during it is read again.
                let imports = finishedImports()
                // The graph's days, which take in the grid's.
                let range = graphRange()
                try await model.load(in: range, asOf: today)
                // Only once read: after a failure the calendar coming back tries again.
                readImports = imports
                let history = try await linkedHistory(before: range)
                uploaded = history.uploaded
                try await reloadRacesAndGoals()
                // A course deleted on the iPhone (MAC-108) leaves no inspector behind.
                if let id = selectedCourseID, !courses.courses.contains(where: { $0.id == id }) { selectedCourseID = nil }
                errorMessage = nil
                await reloadSeason()
                graph = await makeGraph(in: range, history: history, asOf: today)
                revision += 1
            } catch {
                // Another month's graph above this one would mislead.
                if graph?.days != graphRange() { graph = nil }
                errorMessage = "The calendar couldn't be read: \(error.localizedDescription)"
                return
            }
        }
    }

    /// Shows the month `offset` months from the shown one.
    public func showMonth(offset: Int, asOf today: Date = .now) async {
        guard let next = calendar.date(byAdding: .month, value: offset, to: month) else { return }
        month = next
        await load(asOf: today)
    }

    /// Shows the month containing `today`.
    public func showToday(asOf today: Date = .now) async {
        month = Self.monthStart(containing: today, calendar: calendar)
        await load(asOf: today)
    }

    /// Shows the month containing `date`.
    func showMonth(containing date: Date, asOf today: Date) async {
        month = Self.monthStart(containing: date, calendar: calendar)
        await load(asOf: today)
    }

    /// Shows the month `other` shows: for a view model that takes its place.
    func show(monthOf other: MonthCalendarViewModel, asOf today: Date = .now) async {
        month = Self.monthStart(containing: other.month.addingTimeInterval(15 * 86_400), calendar: calendar)
        await load(asOf: today)
    }

    // MARK: - The grid

    /// The shown month in whole weeks.
    public func weeks(asOf today: Date = .now) -> [Week] {
        refreshCardCachesIfNeeded()
        let calendar = self.calendar
        let statistics = StatisticsCalculator(estimator: TRIMPPlanEstimator())
        let workouts = Dictionary(model.workouts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let activities = Dictionary(model.activities.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let plansByActivity = Dictionary(
            model.plans.compactMap { plan in plan.completedActivityID.map { ($0, plan) } },
            uniquingKeysWith: { first, _ in first }
        )
        let todayStart = calendar.startOfDay(for: today)

        func entry(for plan: PlannedActivity) -> Entry? {
            // A plan whose workout is here is shown by that workout, on the day it was done.
            if let id = plan.completedActivityID, activities[id] != nil || uploaded.contains(id) { return nil }
            let status: Status = plan.completedActivityID != nil ? .doneNotUploaded
                : calendar.startOfDay(for: plan.date) < todayStart ? .missed : .planned
            let workout = workouts[plan.workoutID]
            let summary = cardSummary(of: plan, workout: workout)
            var entry = Entry(
                id: plan.id, planID: plan.id, status: status, title: summary.name ?? "Workout",
                symbolName: summary.sport.symbolName(venue: summary.venue),
                duration: summary.duration, distanceMeters: summary.distanceMeters,
                isEstimated: summary.isDurationEstimated || summary.isDistanceEstimated
            )
            if status != .missed {
                entry.intensity = intensity(of: plan, workout: workout)
                entry.load = summary.load
                entry.isLoadEstimated = summary.isLoadEstimated
            }
            return entry
        }

        func entry(for activity: Activity) -> Entry {
            let plan = plansByActivity[activity.id]
            let workout = plan.flatMap { workouts[$0.workoutID] }
            var entry = Entry(
                id: activity.id, planID: plan?.id, status: .completed,
                title: Self.title(of: activity, workout: workout),
                symbolName: activity.sport.symbolName(venue: activity.venue),
                duration: activity.duration, distanceMeters: activity.distanceMeters, isEstimated: false
            )
            entry.intensity = intensity(of: activity)
            entry.start = activity.start
            entry.climbMeters = activity.significantClimbMeters
            let load = load(of: activity, calculator: statistics)
            entry.load = load?.value
            entry.isLoadEstimated = load?.method.isEstimate ?? false
            if let plan, let workout {
                entry.planned = expectation(of: plan, workout: workout, before: activity)
            }
            return entry
        }

        let range = gridRange()
        // Once for the whole grid.
        let micros = microCycles()
        var weeks: [Week] = []
        var date = range.lowerBound
        while date < range.upperBound {
            var days: [Day] = []
            var planned = Totals()
            var completed = Totals()
            var notUploaded = 0
            for _ in 0..<7 {
                let done = model.activities
                    .filter { calendar.isDate($0.start, inSameDayAs: date) }
                    .sorted { $0.start < $1.start }
                    .map { entry(for: $0) }
                let pending = model.plans
                    .filter { calendar.isDate($0.date, inSameDayAs: date) }
                    .sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
                    .compactMap { entry(for: $0) }
                let entries = done + pending
                for entry in entries {
                    switch entry.status {
                    case .planned: planned.add(entry)
                    case .completed: completed.add(entry)
                    case .doneNotUploaded: notUploaded += 1
                    case .missed: break
                    }
                }
                days.append(Day(
                    date: date, isInMonth: calendar.isDate(date, equalTo: month, toGranularity: .month),
                    isToday: date == todayStart, entries: entries,
                    races: model.races.filter { calendar.isDate($0.date, inSameDayAs: date) }
                        .sorted { ($0.priority.rank, $0.name, $0.id.uuidString) < ($1.priority.rank, $1.name, $1.id.uuidString) }
                ))
                guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { return weeks }
                date = next
            }
            weeks.append(Week(
                days: days, planned: planned, completed: completed, notUploadedCount: notUploaded,
                cycles: cycleSegments(of: micros, days: days.map(\.date), isFirstWeek: weeks.isEmpty)
            ))
        }
        return weeks
    }

    // MARK: - Selecting

    public func select(_ entry: Entry) {
        deselect()
        selectedEntryID = entry.id
        requestInspector()
    }

    func select(planID: UUID) {
        deselect()
        selectedEntryID = planID
        requestInspector()
    }

    func requestInspector() {
        inspectorRequests += 1
    }

    public func deselect() {
        selectedEntryID = nil
        selectedTemplateID = nil
        selectedRaceID = nil
        selectedGoalID = nil
        selectedPlanID = nil
        selectedCycleID = nil
        selectedCourseID = nil
        newItemID = nil
        planningDay = nil
        selectedDays = []
        dayAnchor = nil
    }

    /// The id of what is selected, of whatever kind; `nil` with nothing selected.
    var selectionID: UUID? {
        selectedEntryID ?? selectedTemplateID ?? selectedRaceID ?? selectedGoalID ?? selectedPlanID ?? selectedCycleID
            ?? selectedCourseID
    }

    /// Whether something only the library panel shows is selected: a library workout, a goal, a training plan or a
    /// course. Put away with the panel.
    var hasLibrarySelection: Bool {
        selectedTemplateID != nil || selectedGoalID != nil || selectedPlanID != nil || selectedCourseID != nil
    }

    /// Whether a race, goal, training plan, cycle or course is selected, whose inspector may want the keyboard.
    var hasRecordSelection: Bool {
        selectedRaceID != nil || selectedGoalID != nil || selectedPlanID != nil || selectedCycleID != nil
            || selectedCourseID != nil
    }

    /// Whether `entry` is the selected one. A selected plan stays selected when its workout arrives and
    /// the entry becomes that of the completed workout.
    public func isSelected(_ entry: Entry) -> Bool {
        selectedEntryID != nil && (entry.id == selectedEntryID || entry.planID == selectedEntryID)
    }

    /// The selected workout among those of `weeks`; `nil` without a selection, or when it isn't in them,
    /// as after going to another month.
    public func selectedEntry(in weeks: [Week]) -> Entry? {
        weeks.lazy.flatMap(\.days).flatMap(\.entries).first(where: isSelected)
    }

    /// The plan with `id` among the loaded ones.
    public func plan(id: UUID) -> PlannedActivity? {
        model.plans.first { $0.id == id }
    }

    /// The workout the plan with `id` schedules.
    public func workout(ofPlan id: UUID) -> StructuredWorkout? {
        guard let plan = plan(id: id) else { return nil }
        return model.workouts.first { $0.id == plan.workoutID }
    }

    // MARK: - Moving and copying

    /// What dropping the plan with `planID` on `day` would do, or `nil` if it can't be dropped there.
    /// The day must be another one than the plan's, today or later. A plan is moved, or copied when the
    /// athlete asks for that; a plan linked to a completed workout is history and can only be copied.
    ///
    /// - Parameter wantsCopy: Whether the athlete holds the copy key (Option).
    public func dropAction(planID: UUID, to day: Date, wantsCopy: Bool, asOf today: Date = .now) -> DropAction? {
        guard let plan = plan(id: planID) else { return nil }
        let calendar = self.calendar
        guard !calendar.isDate(plan.date, inSameDayAs: day),
              calendar.startOfDay(for: day) >= calendar.startOfDay(for: today)
        else { return nil }
        return wantsCopy || plan.completedActivityID != nil ? .copy : .move
    }

    /// Does what ``dropAction(planID:to:wantsCopy:asOf:)`` says.
    @discardableResult
    public func drop(planID: UUID, on day: Date, wantsCopy: Bool, asOf today: Date = .now) async -> Bool {
        switch dropAction(planID: planID, to: day, wantsCopy: wantsCopy, asOf: today) {
        case .move: await move(planID: planID, to: day, asOf: today)
        case .copy: await copy(planID: planID, to: day, asOf: today)
        case nil: false
        }
    }

    /// Moves the plan with `id` to `day`, keeping its time of day. The iPhone gets the change through
    /// iCloud, and puts it on the Watch when it is next opened.
    ///
    /// - Returns: Whether the plan was moved.
    @discardableResult
    public func move(planID: UUID, to day: Date, asOf today: Date = .now) async -> Bool {
        guard dropAction(planID: planID, to: day, wantsCopy: false, asOf: today) == .move else { return false }
        return await change("moved", asOf: today) { [self] in
            // The stored plan, not the loaded copy: the iPhone may have linked it since the last load.
            guard let before = try await snapshot(planID: planID), before.plan.completedActivityID == nil else {
                return nil
            }
            var plan = before.plan
            plan.date = Self.date(on: day, atTimeOf: plan.date, calendar: calendar)
            try await model.add(plan, asOf: today)
            return PlanChange(name: "Move Workout", planID: planID, before: before, after: try await snapshot(planID: planID))
        }
    }

    /// Plans the workout of the plan with `id` again on `day`, at the same time of day: a new plan in the
    /// active training plan, with the same workout, load target and course, linked to nothing. Its micro-cycle
    /// follows from its date.
    ///
    /// The copy of a done workout without a course, whose activity has a route here, asks whether the route becomes
    /// the copy's course (IOS-164, ``routeCourseQuestion``): to run the same way again.
    ///
    /// - Returns: Whether the plan was added.
    @discardableResult
    public func copy(planID: UUID, to day: Date, asOf today: Date = .now) async -> Bool {
        guard dropAction(planID: planID, to: day, wantsCopy: true, asOf: today) == .copy else { return false }
        return await change("copied", asOf: today) { [self] in
            guard let source = try await model.stores.planStore.plan(id: planID) else { return nil }
            let copy = PlannedActivity(
                workoutID: source.workoutID,
                date: Self.date(on: day, atTimeOf: source.date, calendar: calendar),
                expectedLoadOverride: source.expectedLoadOverride,
                // The same route: a course belongs to the plan, not to the day (IOS-159).
                courseID: source.courseID,
                notes: source.notes,
                testSegmentID: source.testSegmentID
            )
            try await model.add(copy, asOf: today)
            if source.courseID == nil, model.templateCourseID(for: source) == nil, let activityID = source.completedActivityID {
                // The copy is made: a route that can't be read only leaves the question out.
                routeCourseQuestion = try? await routeQuestion(copyID: copy.id, activityID: activityID, workoutID: source.workoutID)
            }
            return PlanChange(name: "Copy Workout", planID: copy.id, before: nil, after: try await snapshot(planID: copy.id))
        }
    }

    // MARK: - Dates

    /// From the start of the first shown week to the last second of the last one.
    func gridRange() -> ClosedRange<Date> {
        let calendar = self.calendar
        // Normalised again: the athlete's time zone may have changed since `month` was set.
        let start = Self.monthStart(containing: month.addingTimeInterval(15 * 86_400), calendar: calendar)
        let first = MicroCycleViewModel.weekStart(containing: start, calendar: calendar)
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: start) ?? start
        let lastDay = calendar.date(byAdding: .day, value: -1, to: nextMonth) ?? start
        let lastWeek = MicroCycleViewModel.weekStart(containing: lastDay, calendar: calendar)
        let end = calendar.date(byAdding: .day, value: 7, to: lastWeek) ?? nextMonth
        return first...end.addingTimeInterval(-1)
    }

    /// The days of the load and form graph: the grid with two weeks before and after it, to see what led up
    /// to the month and what it leads to.
    func graphRange() -> ClosedRange<Date> {
        let calendar = self.calendar
        let grid = gridRange()
        let start = calendar.date(byAdding: .day, value: -14, to: grid.lowerBound) ?? grid.lowerBound
        // From the day after the grid, so that a clock change doesn't shift the end into another day.
        let afterGrid = grid.upperBound.addingTimeInterval(1)
        let end = calendar.date(byAdding: .day, value: 14, to: afterGrid) ?? afterGrid
        return start...end.addingTimeInterval(-1)
    }

    private static func monthStart(containing date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    private static func date(on day: Date, atTimeOf time: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: time)
        return calendar.date(
            bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: parts.second ?? 0, of: day
        ) ?? calendar.startOfDay(for: day)
    }
}
