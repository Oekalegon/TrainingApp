#if os(macOS)
import Foundation
import Testing
import TrainingCore
import TrainingTools
import TrainingToolsMCP
@testable import TrainingAppKit

@Suite("Claude's draft in the Mac app (KIT-20)")
@MainActor
struct DraftSessionTests {
    private func model() async throws -> TrainingModel {
        let athlete = AthleteProfile(
            sex: .male, paceModel: PaceModel(thresholdPaceSecondsPerKilometer: 240), timeZone: .current,
            heartRateZoneHistory: [])
        let store = try await TrainingAppEnvironment.openStore(cloudKitDatabase: .none, isStoredInMemoryOnly: true)
        return try await TrainingAppEnvironment.model(on: store, athlete: athlete)
    }

    private func call(_ server: MCPServer, _ name: String, _ arguments: String) async throws -> String {
        let message = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(name)","arguments":\#(arguments)}}"#
        let reply = try #require(await server.handle(Data(message.utf8)))
        let object = try #require(try JSONSerialization.jsonObject(with: reply) as? [String: Any])
        let result = try #require(object["result"] as? [String: Any])
        let text = try #require((result["content"] as? [[String: Any]])?.first?["text"] as? String)
        #expect(result["isError"] as? Bool == false, "\(text)")
        return text
    }

    /// Has Claude make a workout and plan it a week from now.
    private func draft(_ server: MCPServer) async throws {
        let made = try await call(
            server, "create_workout",
            #"{"name":"Intervals","sport":"running","blocks":[{"repetitions":6,"steps":[{"kind":"work","meters":800,"heartRateZone":4}]}]}"#)
        let id = try #require(
            (try JSONSerialization.jsonObject(with: Data(made.utf8)) as? [String: Any])?["workoutID"] as? String)
        let day = Date.now.addingTimeInterval(7 * 86_400).formatted(.iso8601.year().month().day())
        _ = try await call(server, "add_planned_activity", #"{"planned":[{"date":"\#(day)","workoutID":"\#(id)"}]}"#)
    }

    private var everything: ClosedRange<Date> { .distantPast ... .distantFuture }

    @Test("a draft is shown for review and reaches the stores only when approved")
    func approve() async throws {
        let model = try await model()
        let drafts = DraftSession()
        let server = TrainingServer.mcpServer(model: { model }, drafts: drafts)
        _ = try await call(server, "get_athlete_profile", "{}")
        #expect(drafts.review == nil)

        try await draft(server)
        let review = try #require(drafts.review)
        #expect(review.workouts.map(\.change) == [.added])
        #expect(review.workouts.first?.title == "Intervals")
        #expect(review.workouts.first?.detail?.hasPrefix("New workout: 6 × (") == true)
        #expect(try await model.stores.planStore.plans(in: everything).isEmpty)

        try await drafts.approve(revision: review.revision, on: model)
        #expect(drafts.review == nil)
        #expect(try await model.stores.planStore.plans(in: everything).count == 1)
        #expect(try await model.stores.workoutStore.workouts().contains { $0.name == "Intervals" })
    }

    @Test("approving an older review is refused and the newer one is shown")
    func staleReview() async throws {
        let model = try await model()
        let drafts = DraftSession()
        let server = TrainingServer.mcpServer(model: { model }, drafts: drafts)
        try await draft(server)
        let old = try #require(drafts.review).revision
        try await draft(server)
        await #expect(throws: PlanSandboxError.changedSinceReview) {
            try await drafts.approve(revision: old, on: model)
        }
        #expect(drafts.review?.workouts.count == 2)
        #expect(try await model.stores.planStore.plans(in: everything).isEmpty)
    }

    @Test("discarding drops the draft")
    func discard() async throws {
        let model = try await model()
        let drafts = DraftSession()
        let server = TrainingServer.mcpServer(model: { model }, drafts: drafts)
        try await draft(server)
        await drafts.discard()
        #expect(drafts.review == nil)
        _ = try await call(server, "diff_sandbox", "{}")
        #expect(drafts.review == nil)
    }

    @Test("added, changed and removed notes are shown, with what they replace")
    func noteRows() async throws {
        let model = try await model()
        let workout = StructuredWorkout(name: "Easy", sport: .running, blocks: [])
        let today = Date(timeIntervalSince1970: 1_766_232_000)
        let changed = PlannedActivity(workoutID: workout.id, date: today, notes: "Mine.")
        let removed = PlannedActivity(workoutID: workout.id, date: today.addingTimeInterval(86_400), notes: "Old.")
        let cycle = TrainingCycle(
            level: .meso, phase: .base, name: "Base", dateRange: today...today.addingTimeInterval(6 * 86_400))
        try await model.stores.athleteStore.save(model.athlete)
        try await model.stores.workoutStore.upsert([workout])
        try await model.stores.planStore.upsert([changed, removed])
        try await model.stores.cycleStore.upsert([cycle])
        let sandbox = try await PlanSandbox(
            snapshotOf: model.stores, range: today...today.addingTimeInterval(30 * 86_400), races: [])
        try await sandbox.edit { draft in
            for index in draft.plans.indices {
                draft.plans[index].notes = draft.plans[index].id == changed.id ? "Theirs." : nil
            }
            draft.cycles[0].notes = "Why."
        }
        let review = DraftReview(diff: await sandbox.diff(), library: [workout], currentPlanName: nil, timeZone: .gmt)
        #expect(review.workouts.map(\.detail) == ["Notes: Theirs.\nNotes were: Mine.", "Notes removed: Old."])
        #expect(review.cycles.count == 1)
        #expect(review.cycles.first?.detail?.hasSuffix("\nNotes: Why.") == true)
    }

    @Test("an added one shows its notes, and a removed one the notes that go with it")
    func addedAndRemovedNotes() async throws {
        let model = try await model()
        let workout = StructuredWorkout(name: "Easy", sport: .running, blocks: [])
        let today = Date(timeIntervalSince1970: 1_766_232_000)
        let removed = PlannedActivity(workoutID: workout.id, date: today, notes: "Mine.")
        let cycle = TrainingCycle(
            level: .meso, phase: .base, name: "Base", dateRange: today...today.addingTimeInterval(6 * 86_400),
            notes: "My block.")
        try await model.stores.athleteStore.save(model.athlete)
        try await model.stores.workoutStore.upsert([workout])
        try await model.stores.planStore.upsert([removed])
        try await model.stores.cycleStore.upsert([cycle])
        let sandbox = try await PlanSandbox(
            snapshotOf: model.stores, range: today...today.addingTimeInterval(30 * 86_400), races: [])
        try await sandbox.edit { draft in
            draft.plans = [
                PlannedActivity(workoutID: workout.id, date: today.addingTimeInterval(86_400), notes: "Why.")
            ]
            draft.cycles = []
        }
        let review = DraftReview(diff: await sandbox.diff(), library: [workout], currentPlanName: nil, timeZone: .gmt)
        #expect(review.workouts.map(\.change) == [.removed, .added])
        #expect(review.workouts.map(\.detail) == ["Notes: Mine.", "Notes: Why."])
        #expect(review.cycles.first?.change == .removed)
        #expect(review.cycles.first?.detail?.hasSuffix("\nNotes: My block.") == true)
    }

    @Test("a course or test segment set on a planned workout is named, with what it replaces (KIT-42)")
    func courses() async throws {
        let model = try await model()
        let workout = StructuredWorkout(name: "Climb test", sport: .running, blocks: [])
        let today = Date(timeIntervalSince1970: 1_766_232_000)
        let planned = PlannedActivity(workoutID: workout.id, date: today)
        let (hill, climb) = (UUID(), UUID())
        try await model.stores.athleteStore.save(model.athlete)
        try await model.stores.workoutStore.upsert([workout])
        try await model.stores.planStore.upsert([planned])
        let sandbox = try await PlanSandbox(snapshotOf: model.stores, range: today...today, races: [])
        try await sandbox.edit { draft in
            draft.plans[0].courseID = hill
            draft.plans[0].testSegmentID = PlannedActivity.noCourseID
            draft.plans.append(PlannedActivity(
                workoutID: workout.id, date: today.addingTimeInterval(86_400), testSegmentID: climb))
        }
        let review = DraftReview(
            diff: await sandbox.diff(), library: [workout], currentPlanName: nil, timeZone: .gmt,
            courseNames: [hill: "Hill", climb: "Climb"])
        #expect(review.workouts.map(\.detail) == [
            "Course: Hill (was the workout's default)\nTest segment: none (was the workout's default)",
            "Test segment: Climb",
        ])
    }

    @Test("a workout whose cycle alone differs isn't listed, and a day in another year says so")
    func rows() async throws {
        let model = try await model()
        let workout = StructuredWorkout(name: "Easy", sport: .running, blocks: [])
        let today = Date(timeIntervalSince1970: 1_766_232_000)
        var planned = PlannedActivity(workoutID: workout.id, date: today)
        planned.cycleID = UUID()
        try await model.stores.athleteStore.save(model.athlete)
        try await model.stores.workoutStore.upsert([workout])
        try await model.stores.planStore.upsert([planned])
        let sandbox = try await PlanSandbox(snapshotOf: model.stores, range: today...today, races: [])
        try await sandbox.edit { $0.plans[0].cycleID = nil }
        let review = DraftReview(diff: await sandbox.diff(), library: [workout], currentPlanName: nil, timeZone: .gmt)
        #expect(review.workouts.isEmpty)
        #expect(!DraftReview.day(today, in: .gmt, today: today).contains("2025"))
        #expect(DraftReview.day(today, in: .gmt, today: today.addingTimeInterval(60 * 86_400)).contains("2025"))
    }

    @Test("a draft dropped while its sandbox is being made isn't kept")
    func discardWhileMaking() async throws {
        let model = try await model()
        // Without a profile the snapshot fails on that first, when it finishes before the discard.
        try await model.stores.athleteStore.save(model.athlete)
        let drafts = DraftSession()
        let making = Task { try await drafts.sandbox(on: model.stores, today: .now) }
        await Task.yield()
        await drafts.discard()
        await #expect(throws: PlanSandboxError.closed) { _ = try await making.value }
    }

    @Test("switching the server off drops the draft")
    func switchingOff() async throws {
        let model = try await model()
        let name = "DraftSessionTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let server = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: defaults)
        await server.startIfEnabled { model }
        await server.setEnabled(true)
        let mcp = TrainingServer.mcpServer(model: { model }, drafts: server.drafts)
        try await draft(mcp)
        #expect(server.drafts.review != nil)
        await server.setEnabled(false)
        #expect(server.drafts.review == nil)
        defaults.removePersistentDomain(forName: name)
    }
}
#endif
