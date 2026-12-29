import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Performance test results")
@MainActor
struct PerformanceTestSummaryTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private let day = 86_400.0
    private let locale = Locale(identifier: "en_GB")

    private func makeModel() -> (InMemoryStore, TrainingModel) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store
        )
        return (store, TrainingModel(stores: stores, athlete: .fixture(maxHeartRateBPM: 178)))
    }

    /// A 3 km test on `date` whose effort took `seconds`, done and linked to its plan.
    @discardableResult
    private func test(
        _ store: InMemoryStore, _ model: TrainingModel, on date: Date, seconds: Double, courseID: UUID? = nil,
        tags: [ActivityTag]? = nil
    ) async throws -> Activity {
        let workout = try BuiltInWorkoutTemplates.timeTrial3K.instantiate()
        var plan = PlannedActivity(workoutID: workout.id, date: date)
        plan.courseID = courseID
        var activity = Activity(
            source: .healthKit(UUID()), sport: .running, start: date, duration: 900 + seconds + 600,
            steps: [
                ActivityStep(block: 0, repetition: 0, step: 0, start: date, end: date.addingTimeInterval(900)),
                ActivityStep(
                    block: 1, repetition: 0, step: 0, start: date.addingTimeInterval(900),
                    end: date.addingTimeInterval(900 + seconds), distanceMeters: 3000),
                ActivityStep(
                    block: 2, repetition: 0, step: 0, start: date.addingTimeInterval(900 + seconds),
                    end: date.addingTimeInterval(1500 + seconds)),
            ])
        activity.linkedPlanID = plan.id
        activity.tags = tags
        plan.completedActivityID = activity.id
        try await model.add(workout)
        try await model.add(plan)
        try await store.upsert([activity])
        return activity
    }

    private func load(_ activity: Activity, _ model: TrainingModel) async -> PerformanceTestSummary? {
        await PerformanceTestLoader.load(forActivity: activity, model: model, distanceSystem: .metric, locale: locale)
    }

    @Test("a test is compared with the last earlier one of its kind")
    func comparedWithLast() async throws {
        let (store, model) = makeModel()
        try await test(store, model, on: start, seconds: 800)
        try await test(store, model, on: start.addingTimeInterval(day), seconds: 750)
        let latest = try await test(store, model, on: start.addingTimeInterval(2 * day), seconds: 720)

        let summary = try #require(await load(latest, model))

        #expect(summary.rows.first == .init(label: "Time", value: "12:00", change: "30 s faster"))
        #expect(summary.rows[1] == .init(label: "Pace", value: "4:00 /km", change: "10 s/km faster"))
    }

    @Test("a test in snow, or on another course, isn't compared with")
    func onlyComparable() async throws {
        let (store, model) = makeModel()
        try await test(store, model, on: start, seconds: 800, tags: [try #require(ActivityTag("snow"))])
        try await test(store, model, on: start.addingTimeInterval(day), seconds: 750, courseID: UUID())
        let latest = try await test(store, model, on: start.addingTimeInterval(2 * day), seconds: 720)

        let summary = try #require(await load(latest, model))

        #expect(summary.rows.first?.change == nil)
        #expect(summary.notes.first == "No earlier test on the same course to compare with.")
    }

    @Test("a test that can't be measured says why")
    func failure() async throws {
        let (store, model) = makeModel()
        var activity = try await test(store, model, on: start, seconds: 720)
        activity.steps = []
        try await store.upsert([activity])

        let summary = try #require(await load(activity, model))

        #expect(summary.rows.isEmpty)
        #expect(summary.failure != nil)
    }

    @Test("a climb without its laps asks for them")
    func climbFailure() {
        let summary = PerformanceTestSummary.failure(.effortNotLocated, purpose: .climbTimeTrial)

        #expect(summary.failure?.contains("press lap at the foot and at the top") == true)
    }

    @Test("an activity without a plan has no test result")
    func noPlan() async {
        let (_, model) = makeModel()
        let activity = Activity(source: .healthKit(UUID()), sport: .running, start: start, duration: 600)

        #expect(await load(activity, model) == nil)
    }
}
