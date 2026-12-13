import Foundation
import os
import TrainingCore

/// What a new-workout notification says (IOS-174), apart from how it is posted.
public struct WorkoutNotification: Equatable, Sendable {
    /// The activity a tap opens; also the notification's identifier, so the same workout is never shown twice.
    public let activityID: UUID
    /// The activity's name: the athlete's own, else its plan's workout, else its sport.
    public let title: String
    /// The sport, when the name isn't already the sport's.
    public let subtitle: String?
    /// "42:10 · 8.2 km · Load 65": the figures a workout card shows; a missing distance or load is left out.
    public let body: String

    /// The key the activity's id is stored under in the notification's `userInfo`.
    public static let activityIDKey = "activityID"

    /// The activity a tapped notification is about, read from its `userInfo`.
    public static func activityID(fromUserInfo userInfo: [AnyHashable: Any]) -> UUID? {
        (userInfo[activityIDKey] as? String).flatMap(UUID.init(uuidString:))
    }
}

/// Whether the athlete lets the app post notifications, as far as the app needs to know.
public enum WorkoutNotificationPermission: Sendable {
    /// Never asked.
    case notDetermined
    case denied
    /// Allowed, also provisionally.
    case allowed
}

/// Posts notifications (IOS-174): a seam over `UNUserNotificationCenter`, so tests never touch the real one.
@MainActor
public protocol WorkoutNotificationPosting {
    func permission() async -> WorkoutNotificationPermission
    /// Asks the athlete; `true` when allowed.
    func requestPermission() async -> Bool
    func post(_ notification: WorkoutNotification) async
}

/// Posts a notification for each workout that arrives while the app is in the background (IOS-174).
///
/// New means: never seen before by this check, started within the last day (``reach``) and after the first check ran,
/// so neither the first import of a history nor an old workout that turns up later notifies. A calendar placeholder
/// doesn't, nor does joining activities that were already seen. Every check, also one while the app is open, records
/// the recent activities as seen; only one in the background posts. What was seen is kept in `UserDefaults`, on this
/// device only.
@MainActor
public final class NewWorkoutNotifier {
    private static let logger = Logger(subsystem: "TrainingApp", category: "WorkoutNotification")

    /// The switch in More ▸ Notifications: on unless turned off.
    public static let isEnabledKey = "newWorkoutNotifications.isEnabled"
    /// How long after its start a workout still notifies.
    static let reach: TimeInterval = 86_400
    private static let sinceKey = "newWorkoutNotifications.since"
    private static let seenKey = "newWorkoutNotifications.seen"

    private let model: TrainingModel
    private let poster: any WorkoutNotificationPosting
    private let defaults: UserDefaults
    private let distanceSystem: DistanceSystem
    private let statisticsCalculator = StatisticsCalculator()

    public init(
        model: TrainingModel, poster: any WorkoutNotificationPosting, defaults: UserDefaults = .standard,
        distanceSystem: DistanceSystem = .deviceDefault
    ) {
        self.model = model
        self.poster = poster
        self.defaults = defaults
        self.distanceSystem = distanceSystem
    }

    /// Whether the athlete wants these notifications; on by default.
    public var isEnabled: Bool {
        get { defaults.object(forKey: Self.isEnabledKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.isEnabledKey) }
    }

    /// Finds the workouts not seen yet, posts a notification for each when `isInBackground` and the switch is on, and
    /// records them as seen either way. The first call only notes the time.
    ///
    /// - Parameters:
    ///   - today: The current time.
    ///   - isInBackground: Whether the app is in the background (or was launched there): a workout imported while the
    ///     app is open is already on screen, so it doesn't notify.
    /// - Returns: What was posted, oldest first.
    @discardableResult
    public func check(asOf today: Date, isInBackground: Bool) async -> [WorkoutNotification] {
        guard let since = defaults.object(forKey: Self.sinceKey) as? Date else {
            defaults.set(today, forKey: Self.sinceKey)
            return []
        }
        let from = max(since, today.addingTimeInterval(-Self.reach))
        let until = today.addingTimeInterval(Self.reach)
        guard from <= until, let items = try? await model.stores.activityStore.activityListItems(in: from...until) else {
            return []
        }
        var seen = seen
        var found: [ActivityListItem] = []
        for item in items where item.start >= from && seen[item.id.uuidString] == nil {
            seen[item.id.uuidString] = item.start
            guard !item.isCalendarImport else { continue }
            // Joining two activities that were seen makes no new workout.
            let pieces = (try? await model.components(ofJoinedActivity: item.id)) ?? []
            guard !pieces.contains(where: { seen[$0.id.uuidString] != nil }) else { continue }
            found.append(item)
        }
        // Merged with what is stored now: a check that ran during this one's awaits (the app opening while a background
        // import runs, or two deliveries from Health) recorded its own, which a plain write would drop, so a workout
        // could notify again.
        self.seen = self.seen.merging(seen) { stored, _ in stored }
            .filter { $0.value >= today.addingTimeInterval(-2 * Self.reach) }
        guard isInBackground, isEnabled, !found.isEmpty else { return [] }

        var posted: [WorkoutNotification] = []
        for item in found.sorted(by: { $0.start < $1.start }) {
            guard let activity = try? await model.stores.activityStore.activity(id: item.id) else { continue }
            let notification = Self.notification(
                for: activity, name: await name(of: activity), load: load(of: activity), distanceSystem: distanceSystem)
            await poster.post(notification)
            posted.append(notification)
        }
        Self.logger.info("Posted \(posted.count, privacy: .public) new-workout notification(s)")
        return posted
    }

    /// Whether the athlete lets the app post notifications.
    public func permission() async -> WorkoutNotificationPermission {
        await poster.permission()
    }

    /// Asks for permission to post, once, while the switch is on and the athlete was never asked. Called once the
    /// athlete has connected Health, so the question comes with the app in use rather than out of nowhere on first
    /// launch, and when the switch is turned on.
    public func requestPermissionIfNeeded() async {
        guard isEnabled, await poster.permission() == .notDetermined else { return }
        _ = await poster.requestPermission()
    }

    /// The notification for `activity`.
    ///
    /// - Parameters:
    ///   - name: What the activity is called (``MicroCycleViewModel/activityTitle(for:)``'s rule).
    ///   - load: Its TRIMP, as on the workout cards; `nil` or one that rounds to nothing is left out.
    static func notification(
        for activity: Activity, name: String, load: Double?, distanceSystem: DistanceSystem
    ) -> WorkoutNotification {
        let sport = activity.sport.displayName
        let distance = activity.distanceMeters.flatMap { $0 > 0 ? WorkoutBlockCard.distanceText($0, in: distanceSystem) : nil }
        let loadText = WorkoutFigures.Row.shownLoad(load).map { "Load \($0.formatted(WorkoutCardStyle.loadFormat))" }
        let body = [ActivityDetailViewModel.timeText(activity.duration), distance, loadText]
            .compactMap(\.self).joined(separator: " · ")
        return WorkoutNotification(
            activityID: activity.id, title: name, subtitle: name == sport ? nil : sport, body: body)
    }

    /// The athlete's own name, else the linked plan's workout, else the sport: as the cards name it. Read from the
    /// stores, since in the background no plans are loaded.
    private func name(of activity: Activity) async -> String {
        if let title = activity.title, !title.isEmpty { return title }
        if let planID = activity.linkedPlanID,
           let plan = try? await model.stores.planStore.plan(id: planID),
           let workout = try? await model.stores.workoutStore.workout(id: plan.workoutID), !workout.name.isEmpty {
            return workout.name
        }
        return activity.sport.displayName
    }

    /// The TRIMP the workout card shows: none when no calculator could score it.
    private func load(of activity: Activity) -> Double? {
        let load = statisticsCalculator.summary(for: activity, athlete: model.athlete).load
        return load.confidence > 0 ? load.value : nil
    }

    /// The start of each activity seen, by id, kept for two days.
    private var seen: [String: Date] {
        get { defaults.dictionary(forKey: Self.seenKey) as? [String: Date] ?? [:] }
        set { defaults.set(newValue, forKey: Self.seenKey) }
    }
}
