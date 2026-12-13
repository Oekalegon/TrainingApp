import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

/// Records what would have been posted.
@MainActor
private final class FakePoster: WorkoutNotificationPosting {
    var current = WorkoutNotificationPermission.notDetermined
    var requests = 0
    var posted: [WorkoutNotification] = []

    func permission() async -> WorkoutNotificationPermission { current }
    func requestPermission() async -> Bool {
        requests += 1
        current = .allowed
        return true
    }
    func post(_ notification: WorkoutNotification) async { posted.append(notification) }
}

@MainActor
@Suite("A notification for each new workout (IOS-174)")
struct NewWorkoutNotifierTests {
    private let today = Date(timeIntervalSince1970: 1_800_000_000)

    private func make() -> (InMemoryStore, TrainingModel, NewWorkoutNotifier, FakePoster, UserDefaults) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store)
        let defaults = UserDefaults(suiteName: "NewWorkoutNotifierTests.\(UUID().uuidString)")!
        let model = TrainingModel(stores: stores, athlete: .fixture())
        let poster = FakePoster()
        return (store, model, NewWorkoutNotifier(model: model, poster: poster, defaults: defaults, distanceSystem: .metric), poster, defaults)
    }

    private func activity(hoursAgo: Double, sport: Sport = .running) -> Activity {
        Activity(source: .healthKit(UUID()), sport: sport, start: today.addingTimeInterval(-hoursAgo * 3600), duration: 2530)
    }

    @Test("the first check posts nothing, whatever was just imported")
    func firstCheck() async throws {
        let (store, _, notifier, poster, _) = make()
        try await store.upsert([activity(hoursAgo: 1)])
        await notifier.check(asOf: today, isInBackground: true)
        await notifier.check(asOf: today, isInBackground: true)
        #expect(poster.posted.isEmpty)
    }

    @Test("a workout that arrives in the background notifies once; an old one that turns up doesn't")
    func newAndRecent() async throws {
        let (store, _, notifier, poster, _) = make()
        await notifier.check(asOf: today.addingTimeInterval(-3 * 86_400), isInBackground: true)
        let new = activity(hoursAgo: 2), old = activity(hoursAgo: 30)
        try await store.upsert([new, old])

        let posted = await notifier.check(asOf: today, isInBackground: true)
        #expect(posted.map(\.activityID) == [new.id])
        await notifier.check(asOf: today, isInBackground: true)
        #expect(poster.posted.map(\.activityID) == [new.id])
    }

    @Test("a workout imported while the app is open is seen, and doesn't notify later in the background")
    func foreground() async throws {
        let (store, _, notifier, poster, _) = make()
        await notifier.check(asOf: today.addingTimeInterval(-86_400), isInBackground: false)
        let run = activity(hoursAgo: 1)
        try await store.upsert([run])
        await notifier.check(asOf: today, isInBackground: false)
        await notifier.check(asOf: today.addingTimeInterval(600), isInBackground: true)
        #expect(poster.posted.isEmpty)
    }

    @Test("the switch turned off posts nothing, and the workouts are still seen")
    func switchedOff() async throws {
        let (store, _, notifier, poster, _) = make()
        await notifier.check(asOf: today.addingTimeInterval(-86_400), isInBackground: true)
        notifier.isEnabled = false
        try await store.upsert([activity(hoursAgo: 1)])
        await notifier.check(asOf: today, isInBackground: true)
        notifier.isEnabled = true
        await notifier.check(asOf: today, isInBackground: true)
        #expect(poster.posted.isEmpty)
    }

    @Test("calendar placeholders and joins of seen workouts don't notify")
    func leftOut() async throws {
        let (store, model, notifier, poster, defaults) = make()
        await notifier.check(asOf: today.addingTimeInterval(-86_400), isInBackground: true)
        var placeholder = activity(hoursAgo: 5)
        placeholder.isCalendarImport = true
        let first = activity(hoursAgo: 3)
        let second = Activity(
            source: .healthKit(UUID()), sport: .running, start: first.start.addingTimeInterval(2600), duration: 600)
        try await store.upsert([placeholder, first, second])
        await notifier.check(asOf: today, isInBackground: false)

        _ = try #require(try await model.joinActivities(first.id, second.id, asOf: today))
        let next = NewWorkoutNotifier(model: model, poster: poster, defaults: defaults, distanceSystem: .metric)
        await next.check(asOf: today, isInBackground: true)
        #expect(poster.posted.isEmpty)
    }

    @Test("permission is asked once, and not with the switch off")
    func permission() async {
        let (_, _, notifier, poster, _) = make()
        notifier.isEnabled = false
        await notifier.requestPermissionIfNeeded()
        #expect(poster.requests == 0)
        notifier.isEnabled = true
        await notifier.requestPermissionIfNeeded()
        await notifier.requestPermissionIfNeeded()
        #expect(poster.requests == 1)
    }

    @Test("the text names the workout and its sport, then duration, distance and load")
    func text() {
        var run = activity(hoursAgo: 1)
        run.distanceMeters = 8_240
        run.title = "Easy Run"
        let named = NewWorkoutNotifier.notification(for: run, name: "Easy Run", load: 64.6, distanceSystem: .metric)
        #expect(named.title == "Easy Run")
        #expect(named.subtitle == "Running")
        #expect(named.body == "42:10 · 8.2 km · Load 65")
        #expect(named.activityID == run.id)

        let bare = NewWorkoutNotifier.notification(
            for: activity(hoursAgo: 1, sport: .strength), name: Sport.strength.displayName, load: 0.2, distanceSystem: .metric)
        #expect(bare.title == Sport.strength.displayName)
        #expect(bare.subtitle == nil)
        #expect(bare.body == "42:10")
    }

    @Test("a tapped notification's activity is read back from its user info")
    func userInfo() {
        let id = UUID()
        #expect(WorkoutNotification.activityID(fromUserInfo: [WorkoutNotification.activityIDKey: id.uuidString]) == id)
        #expect(WorkoutNotification.activityID(fromUserInfo: [:]) == nil)
    }
}
