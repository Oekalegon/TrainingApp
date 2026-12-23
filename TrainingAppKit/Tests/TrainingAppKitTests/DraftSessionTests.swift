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
