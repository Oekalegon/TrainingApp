import Foundation
import Observation
import TrainingCore

/// Asks the athlete about activities that came in (IOS-146): the Edit screen, one new activity at a time, oldest first.
///
/// New means it started after the app first looked (so a first import of a history asks nothing), within the last
/// week, and was never asked about. What was asked is kept in `UserDefaults`, on this device only, so an activity
/// imported in the background is asked about when the app is next opened.
@Observable @MainActor
public final class NewActivityPrompt {
    /// The activity the sheet is for.
    public struct Request: Identifiable {
        public let activity: Activity
        /// Which one of the activities waiting this is, from 1.
        public let position: Int
        public let total: Int

        public var id: UUID { activity.id }

        /// "New Activity", counted when more than one is waiting.
        public var title: String {
            total > 1 ? "New Activity (\(position) of \(total))" : "New Activity"
        }
    }

    /// "Wed 25 Nov at 16:21 · 5.2 km · 42:10", to tell which activity is asked about; without a distance, none is named.
    static func summary(
        of activity: Activity, timeZone: TimeZone, distanceSystem: DistanceSystem, locale: Locale = .current
    ) -> String {
        var style = Date.FormatStyle(locale: locale).weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        style.timeZone = timeZone
        let distance = activity.distanceMeters.flatMap {
            $0 > 0 ? WorkoutBlockCard.distanceText($0, in: distanceSystem) : nil
        }
        return [activity.start.formatted(style), distance, ActivityDetailViewModel.timeText(activity.duration)]
            .compactMap(\.self).joined(separator: " · ")
    }

    /// How far back an activity is still asked about.
    static let reach: TimeInterval = 7 * 86_400
    private static let sinceKey = "newActivities.since"
    private static let askedKey = "newActivities.asked"

    /// The sheet to show, or `nil`. The view sets it to `nil` on closing and then calls ``advance()``.
    public var request: Request?
    private let model: TrainingModel
    private let defaults: UserDefaults
    private var waiting: [UUID] = []
    private var total = 0
    private var isBusy = false

    public init(model: TrainingModel, defaults: UserDefaults = .standard) {
        self.model = model
        self.defaults = defaults
    }

    /// Looks for activities not asked about yet, and puts the first in ``request``. Does nothing while some are
    /// already waiting. The first call only notes the time.
    public func check(asOf today: Date = .now) async {
        guard request == nil, waiting.isEmpty, !isBusy else { return }
        guard let since = defaults.object(forKey: Self.sinceKey) as? Date else {
            defaults.set(today, forKey: Self.sinceKey)
            return
        }
        isBusy = true
        defer { isBusy = false }
        let from = max(since, today.addingTimeInterval(-Self.reach))
        let until = today.addingTimeInterval(86_400)
        guard from <= until, let items = try? await model.stores.activityStore.activityListItems(in: from...until) else { return }
        var asked = asked
        var found: [ActivityListItem] = []
        for item in items where !item.isCalendarImport && item.start >= from && asked[item.id.uuidString] == nil {
            // Joining two activities the athlete was asked about makes no new one.
            let pieces = (try? await model.components(ofJoinedActivity: item.id)) ?? []
            if pieces.contains(where: { asked[$0.id.uuidString] != nil }) {
                asked[item.id.uuidString] = item.start
            } else {
                found.append(item)
            }
        }
        self.asked = asked.filter { $0.value >= today.addingTimeInterval(-Self.reach) }
        waiting = found.sorted { $0.start < $1.start }.map(\.id)
        total = waiting.count
        await advance()
    }

    /// Records that the sheet for `request` came up, so it isn't asked again whatever the athlete does with it.
    public func shown(_ request: Request) {
        asked[request.id.uuidString] = request.activity.start
    }

    /// Moves on to the next activity waiting, as stored now; one that is gone is passed over.
    public func advance() async {
        guard request == nil else { return }
        while !waiting.isEmpty {
            let id = waiting.removeFirst()
            guard let activity = try? await model.stores.activityStore.activity(id: id) else { continue }
            request = Request(activity: activity, position: total - waiting.count, total: total)
            return
        }
    }

    /// Stops asking about the one on screen and all that wait.
    public func skipAll() async {
        var asked = asked
        for id in waiting {
            guard let activity = try? await model.stores.activityStore.activity(id: id) else { continue }
            asked[id.uuidString] = activity.start
        }
        self.asked = asked
        waiting = []
        request = nil
    }

    /// The start of each activity asked about, by id, as long as it can still be found again.
    private var asked: [String: Date] {
        get { defaults.dictionary(forKey: Self.askedKey) as? [String: Date] ?? [:] }
        set { defaults.set(newValue, forKey: Self.askedKey) }
    }
}
