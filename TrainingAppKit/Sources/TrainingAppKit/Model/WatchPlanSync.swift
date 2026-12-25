import Foundation
import TrainingCore
import TrainingWatchKit

/// Keeps the Apple Watch app's copy of the upcoming planned workouts in step with the plans
/// (WATCH-103), so a run can start from the plan with the phone out of reach.
///
/// Sends the next 7 days of the active plan's planned runs that aren't completed yet, with their
/// workouts, whenever they change. ``WatchScheduleSync`` calls ``sync(asOf:)`` at the start of each
/// of its runs, so this follows exactly the moments the Workout app's schedule does: the app
/// becoming active, a plan saved, deleted or imported, and anything that links or unlinks a plan.
/// A plan is sent when it differs from the last one sent in this run of the app, and again after
/// ``refreshInterval`` even if it doesn't: each plan carries when it was sent, which is how the
/// watch can tell a plan that is current from one the phone hasn't refreshed for days. So calling
/// it often is cheap, and the transport holds the latest plan until a watch with the app installed
/// can take it (see ``WatchSyncChannel``).
///
/// It doesn't follow the More tab's "Send Planned Workouts to Apple Watch" switch, which is
/// about the Workout app's schedule (``WatchScheduleSync/isEnabled``): the watch app is the athlete's
/// own, and its plan is what it records against.
@MainActor
public final class WatchPlanSync {
    private let model: TrainingModel
    private let sender: any WatchSyncSending
    private let links: WatchScreenLinks
    private var lastSent: WatchPlan?
    private var rejectedError: String?

    /// How long an unchanged plan goes unsent before it is sent again, to tell the watch it is
    /// still current (`WatchPlanStore.freshFor` is 24 hours).
    public static let refreshInterval: TimeInterval = 6 * 3600

    /// Why the plan couldn't be handed to the Watch, for a screen to show: it couldn't be encoded,
    /// or the transport refused it; `nil` when the last attempt worked or none was made. A Watch
    /// that isn't paired or has no app yet isn't an error: the transport keeps the plan until one is.
    public var lastError: String? { rejectedError ?? sender.lastSendError }

    /// - Parameters:
    ///   - model: Where the plans and the athlete's time zone come from.
    ///   - sender: What puts the plan on the watch.
    ///   - links: Which screen set each workout template runs with (WATCH-133).
    public init(model: TrainingModel, sender: any WatchSyncSending, links: WatchScreenLinks = WatchScreenLinks()) {
        self.model = model
        self.sender = sender
        self.links = links
    }

    /// Sends the upcoming planned runs to the Watch if they changed since the last send, or the
    /// last send is older than ``refreshInterval``. Does nothing when the stores can't be read.
    ///
    /// Reads only the plans in the next 7 days and the workouts they use, not the whole plan and
    /// library, which grow with every plan made.
    ///
    /// - Parameter now: The current time, injected so tests can pin the window.
    public func sync(asOf now: Date = .now) async {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = model.athlete.timeZone
        let window = WatchSchedulePlanner.window(asOf: now, calendar: calendar)
        let stores = model.stores
        let candidates: [PlannedActivity]
        var workouts: [UUID: StructuredWorkout] = [:]
        var templateSetIDs: [UUID: String] = [:]
        do {
            candidates = try await stores.activePlannedActivities(in: window.lowerBound...window.upperBound)
            for id in Set(candidates.map(\.workoutID)) {
                workouts[id] = try await stores.workoutStore.workout(id: id)
            }
            // The screen set a custom template names (WATCH-133). A built-in template isn't in the store and has none.
            // A store that can't be read skips this send, as an unreadable workout library does: sending the plan
            // without the links would put the default screens on the watch until the next send.
            if let templateStore = stores.templateStore {
                for id in Set(workouts.values.compactMap(\.templateID)) {
                    if let setID = try await templateStore.template(id: id)?.watchScreenSetID { templateSetIDs[id] = setID }
                }
            }
        } catch {
            return
        }
        let drain = await athleteDrainPerHour(asOf: now)
        let plan = Self.plan(
            from: candidates, workouts: workouts, asOf: now, calendar: calendar,
            athlete: model.athlete, paceHistory: model.paceHistory, drainPerHour: drain, links: links, templateSetIDs: templateSetIDs)
        if let lastSent, lastSent.workouts == plan.workouts, now.timeIntervalSince(lastSent.sentAt) < Self.refreshInterval {
            return
        }
        do {
            try sender.send(plan: plan)
            lastSent = plan
            rejectedError = nil
        } catch {
            rejectedError = error.localizedDescription
        }
    }

    /// How far back the watch's battery drain is learned from, in days.
    static let drainDays = 90
    /// How many runs it takes before the drain is sent.
    static let minimumDrainRuns = 2
    /// How many of the latest runs count.
    static let maximumDrainRuns = 10

    private var drainRead: (date: Date, value: Double?)?

    /// The athlete's typical battery drain per hour on the watch, from the runs the watch app recorded
    /// the battery for, or `nil` while there are too few. Read from the store at most once per
    /// ``refreshInterval``, since it loads whole activities.
    private func athleteDrainPerHour(asOf now: Date) async -> Double? {
        if let drainRead, now.timeIntervalSince(drainRead.date) < Self.refreshInterval { return drainRead.value }
        let start = now.addingTimeInterval(-Double(Self.drainDays) * 86400)
        guard let activities = try? await model.stores.activityStore.activities(in: start...now) else { return nil }
        let value = Self.drainPerHour(from: activities)
        drainRead = (now, value)
        return value
    }

    /// The median drain per hour of the latest runs that have one (see `Activity.batteryDrainPerHour`),
    /// `nil` with fewer than ``minimumDrainRuns``.
    static func drainPerHour(from activities: [Activity]) -> Double? {
        let drains = activities.sorted { $0.start > $1.start }.compactMap(\.batteryDrainPerHour)
            .prefix(maximumDrainRuns).sorted()
        guard drains.count >= minimumDrainRuns else { return nil }
        let middle = drains.count / 2
        return drains.count % 2 == 1 ? drains[middle] : (drains[middle - 1] + drains[middle]) / 2
    }

    /// The plan the Watch should have: the planned runs in the next 7 days (today included) that
    /// have a workout and aren't completed. Only runs, because the watch app records runs (WATCH-101);
    /// other sports stay on the Workout app's schedule. Also what the tests use to pin that choice.
    ///
    /// - Parameters:
    ///   - plans: The active plan's planned activities.
    ///   - workouts: Each planned activity's workout, by ID; a plan whose workout is missing is left out.
    ///   - now: The current time, which is also when the plan counts as sent.
    ///   - calendar: In the athlete's time zone, so "today" and the window start where the athlete's day does.
    ///   - athlete: Whose paces the duration of a workout with an open step is forecast from.
    ///   - paceHistory: The athlete's recent runs, which that forecast is made from.
    ///   - drainPerHour: The athlete's typical battery drain, which the watch starts its battery forecast
    ///     from when it has no runs of its own to go by (WATCH-119).
    ///   - links: The app's own links from a template to a screen set, for the built-in templates, which can't carry one (WATCH-133).
    ///   - templateSetIDs: The screen set each custom template names (`WorkoutTemplate.watchScreenSetID`), by template id; it wins over `links`.
    static func plan(
        from plans: [PlannedActivity], workouts: [UUID: StructuredWorkout], asOf now: Date, calendar: Calendar,
        athlete: AthleteProfile? = nil, paceHistory: PaceHistory = .empty, drainPerHour: Double? = nil,
        links: WatchScreenLinks = WatchScreenLinks(), templateSetIDs: [UUID: String] = [:]
    ) -> WatchPlan {
        let calculator = StatisticsCalculator()
        let window = WatchSchedulePlanner.window(asOf: now, calendar: calendar)
        return WatchPlan(workouts: plans.compactMap { plan in
            guard window.contains(plan.date), plan.completedActivityID == nil,
                  let workout = workouts[plan.workoutID], workout.sport == .running
            else { return nil }
            // The same forecast the planned cards show. The watch needs it only for an open step, which has
            // no end of its own (WATCH-119), so it isn't sent otherwise: it would make the plan change
            // every time the pace history does.
            let hasOpenStep = workout.blocks.contains { $0.repetitions > 0 && $0.steps.contains { $0.goal == .open } }
            let duration = hasOpenStep ? athlete.map {
                calculator.projection(for: workout, athlete: $0, paceHistory: paceHistory, before: plan.date).duration
            } : nil
            return WatchPlannedWorkout(
                id: plan.id, date: plan.date, name: workout.name, blocks: workout.blocks,
                typicalDuration: duration.flatMap { $0 > 0 ? $0 : nil }, drainPerHour: drainPerHour,
                screenSetID: workout.templateID.flatMap { templateSetIDs[$0] } ?? links.setID(forTemplate: workout.templateID),
                notes: plan.notes)
        }, sentAt: now)
    }
}
