#if os(macOS)
import Foundation
import Testing
import TrainingCore
import TrainingToolsMCP
@testable import TrainingAppKit

@Suite("The Training server in the Mac app (KIT-14)")
@MainActor
struct TrainingServerTests {
    private func model(sex: BiologicalSex = .male) async throws -> TrainingModel {
        let athlete = AthleteProfile(
            sex: sex, paceModel: PaceModel(thresholdPaceSecondsPerKilometer: 240), timeZone: .current,
            heartRateZoneHistory: [])
        let store = try await TrainingAppEnvironment.openStore(cloudKitDatabase: .none, isStoredInMemoryOnly: true)
        return try await TrainingAppEnvironment.model(on: store, athlete: athlete)
    }

    /// Defaults of the test's own, empty but for the switch.
    private func defaults(enabled: Bool) throws -> UserDefaults {
        let name = "TrainingServerTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defaults.set(enabled, forKey: TrainingServer.enabledKey)
        return defaults
    }

    /// How long a request may take. Tools answer on the main actor, which every `@MainActor` test running in parallel
    /// shares, so a call can wait tens of seconds on a CI runner. Only a server that never answers should get there.
    private static let answerTimeout = 120

    private func deliver(to port: UInt16, token: String) -> ForwardingServer.Delivery {
        ForwardingServer.http(
            url: URL(string: "http://127.0.0.1:\(port)/mcp")!, token: token, timeout: Self.answerTimeout)
    }

    /// A server listening on a fixed port, as the app's does, so that a restart can be seen to keep it.
    ///
    /// The port is below those the system hands out itself (from 49152), which the other tests' connections and listeners
    /// use. Should something else have it anyway, another is tried.
    private func serverOnFixedPort(model: TrainingModel) async throws -> (TrainingServer, port: UInt16) {
        var failure = ""
        for _ in 0..<10 {
            let port = UInt16.random(in: 20_000..<40_000)
            let server = TrainingServer(secrets: MemorySecrets(), port: port, defaults: try defaults(enabled: true))
            await server.startIfEnabled { model }
            if server.state == .running(port: port) { return (server, port) }
            failure = "\(server.state)"
        }
        return try #require(nil, "no port could be opened: \(failure)")
    }

    private func call(_ server: TrainingServer, tool: String, port: UInt16) async throws -> String {
        let deliver = deliver(to: port, token: try server.token())
        let message = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(tool)","arguments":{}}}"#
        return String(decoding: try await deliver(Data(message.utf8)) ?? Data(), as: UTF8.self)
    }

    @Test("switched off, it does not listen or make a token")
    func off() async throws {
        let secrets = MemorySecrets()
        let server = TrainingServer(secrets: secrets, port: 0, defaults: try defaults(enabled: false))
        await server.startIfEnabled { nil }
        #expect(server.state == .off)
        #expect(try secrets.read() == nil)
    }

    @Test("switched on, it answers with the profile the app runs on, and stops")
    func serves() async throws {
        let model = try await model()
        let server = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: try defaults(enabled: true))
        await server.startIfEnabled { model }
        guard case .running(let port) = server.state else {
            Issue.record("not running: \(server.state)")
            return
        }
        let answer = try await call(server, tool: "get_athlete_profile", port: port)
        #expect(answer.contains(#""isError":false"#), "\(answer)")
        #expect(answer.contains("240"))
        await server.stop()
        #expect(server.state == .off)
    }

    @Test("a listener the system ends shows as failed, and can be started again")
    func listenerStopped() async throws {
        let model = try await model()
        let server = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: try defaults(enabled: true))
        await server.startIfEnabled { model }
        let listener = try #require(server.listener)
        server.listenerStopped(listener, LocalMCPServer.StartError.stoppedListening(port: 1, reason: "gone"))
        #expect(server.state == .failed("The server on port 1 stopped: gone"))
        await listener.stop()
        await server.startIfEnabled { model }
        guard case .running = server.state else {
            Issue.record("not running: \(server.state)")
            return
        }
        await server.stop()
    }

    @Test("the switch starts and stops the server and is remembered, with the consent")
    func switching() async throws {
        let model = try await model()
        let defaults = try defaults(enabled: false)
        let server = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: defaults)
        #expect(server.needsConsent)
        await server.startIfEnabled { model }
        #expect(server.state == .off)
        await server.setEnabled(true)
        guard case .running = server.state else {
            Issue.record("not running: \(server.state)")
            return
        }
        let reopened = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: defaults)
        #expect(reopened.isEnabled && !reopened.needsConsent)
        await server.setEnabled(false)
        #expect(server.state == .off && server.listener == nil)
        #expect(!defaults.bool(forKey: TrainingServer.enabledKey))
    }

    @Test("switching quickly ends as the last switch said, with nothing left listening")
    func quickSwitching() async throws {
        let model = try await model()
        let server = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: try defaults(enabled: false))
        await server.startIfEnabled { model }
        async let on: Void = server.setEnabled(true)
        async let off: Void = server.setEnabled(false)
        _ = await (on, off)
        // Whichever was asked for last, nothing may be left over from the other.
        #expect((server.listener != nil) == server.isEnabled)
        await server.setEnabled(false)
        #expect(server.state == .off && server.listener == nil)
    }

    @Test("a new token replaces the old one, which the restarted server refuses, on the same port")
    func regenerate() async throws {
        let model = try await model()
        let (server, port) = try await serverOnFixedPort(model: model)
        let old = try server.token()
        for _ in 0..<5 {
            let new = try await server.regenerateToken()
            #expect(try new != old && new == server.token())
            #expect(server.state == .running(port: port))
        }
        await #expect(throws: ForwardingServer.Refused.self) {
            _ = try await deliver(to: port, token: old)(
                Data(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8))
        }
        #expect(try await call(server, tool: "get_athlete_profile", port: port).contains(#""isError":false"#))
        await server.stop()
    }

    @Test("the status says whether it is off, waiting for data, or never getting any")
    func status() async throws {
        let off = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: try defaults(enabled: false))
        #expect(off.statusText(dataFailed: true) == "Off")
        let waiting = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: try defaults(enabled: true))
        #expect(waiting.statusText(dataFailed: false) == "Starts once Training has opened its data")
        #expect(waiting.statusText(dataFailed: true) == "Not running: Training couldn't open its data")
        let model = try await model()
        await waiting.startIfEnabled { model }
        #expect(waiting.statusText(dataFailed: false).hasPrefix("On, at 127.0.0.1 port "))
        await waiting.stop()
    }

    @Test("the token is long, random and kept")
    func token() throws {
        let server = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: try defaults(enabled: true))
        let other = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: try defaults(enabled: true))
        let token = try server.token()
        #expect(try token.count == 43 && token == server.token() && token != other.token())
    }

    @Test("a result says when the iPhone was last heard from (KIT-25)")
    func lastPhoneLink() async throws {
        let model = try await model(sex: .male)
        let context = try await TrainingServer.context(
            of: { model }, today: .now, lastPhoneLink: Date(timeIntervalSince1970: 1_797_930_000))
        #expect(context.lastPhoneLink == Date(timeIntervalSince1970: 1_797_930_000))

        let server = TrainingServer.mcpServer(
            model: { model }, lastPhoneLink: { Date(timeIntervalSince1970: 1_797_930_000) })
        let reply = try #require(
            await server.handle(
                Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_athlete_profile","arguments":{}}}"#.utf8)))
        #expect(String(decoding: reply, as: UTF8.self).contains(#"\"lastPhoneLink\""#))
    }

    @Test("a client gets the steps of a workout in the app's library (KIT-29)")
    func workoutSteps() async throws {
        let model = try await model()
        let workout = StructuredWorkout(
            name: "Intervals", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(180))], repetitions: 5)])
        try await model.stores.workoutStore.upsert([workout])
        let server = TrainingServer.mcpServer(model: { model })
        let message = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_workout","arguments":{"workoutIDs":["\#(workout.id)"]}}}"#
        let reply = String(decoding: try #require(await server.handle(Data(message.utf8))), as: UTF8.self)
        #expect(reply.contains(#""isError":false"#), "\(reply)")
        #expect(reply.contains(#"\"repetitions\":5"#) && reply.contains(#"\"totalTimedSeconds\":900"#), "\(reply)")
    }

    @Test("a race a client adds or changes is saved through the model, and the screens are told (APP-79)")
    func raceWrites() async throws {
        let model = try await model()
        var changes = 0
        let server = TrainingServer.mcpServer(model: { model }, storesChanged: { changes += 1 })
        func call(_ name: String, _ arguments: String) async throws -> String {
            let message = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(name)","arguments":\#(arguments)}}"#
            return String(decoding: try #require(await server.handle(Data(message.utf8))), as: UTF8.self)
        }

        let date = Date.now.addingTimeInterval(60 * 86_400).formatted(.iso8601.year().month().day())
        let added = try await call(
            "add_race", #"{"name":"Ten","date":"\#(date)","priority":"primary","distanceMeters":10000}"#)
        #expect(added.contains(#""isError":false"#), "\(added)")
        // In what the app shows, not only in the store.
        let race = try #require(model.races.first)
        #expect(race.name == "Ten" && changes == 1)

        let updated = try await call("update_race", #"{"id":"\#(race.id)","priority":"secondary"}"#)
        #expect(updated.contains(#""isError":false"#), "\(updated)")
        #expect(model.races.map(\.priority) == [.secondary] && changes == 2)

        let listed = try await call("list_courses", "{}")
        #expect(listed.contains(#""isError":false"#), "\(listed)")
    }

    @Test("the calendar's list of races shows one a client added (APP-79)")
    func calendarFollows() async throws {
        let model = try await model()
        let session = PlanningSession(makeModel: { model })
        let server = TrainingServer(secrets: MemorySecrets(), port: 0, defaults: try defaults(enabled: true))
        session.server = server
        await session.open()
        guard case .ready(let viewModel) = session.state, case .running(let port) = server.state else {
            Issue.record("not open: \(server.state)")
            return
        }
        #expect(viewModel.allRaces.isEmpty)

        let date = Date.now.addingTimeInterval(60 * 86_400).formatted(.iso8601.year().month().day())
        let deliver = deliver(to: port, token: try server.token())
        let message = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"add_race","arguments":{"name":"Ten","date":"\#(date)","priority":"primary","distanceMeters":10000}}}"#
        let answer = String(decoding: try await deliver(Data(message.utf8)) ?? Data(), as: UTF8.self)
        #expect(answer.contains(#""isError":false"#), "\(answer)")
        #expect(viewModel.allRaces.map(\.name) == ["Ten"])
        await server.stop()
    }

    @Test("a client renames a course, which is saved at once and shown (KIT-42)")
    func renamesCourse() async throws {
        let model = try await model()
        let course = try await model.save(Course(
            name: "Loop",
            points: [CoursePoint(latitude: 59.9, longitude: 10.7), CoursePoint(latitude: 59.91, longitude: 10.7)],
            source: .drawn))
        let server = TrainingServer.mcpServer(model: { model })
        let message = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"rename_course","arguments":{"courseID":"\#(course.id)","name":"Hill"}}}"#
        let answer = String(decoding: try #require(await server.handle(Data(message.utf8))), as: UTF8.self)
        #expect(answer.contains(#""isError":false"#), "\(answer)")
        #expect(model.courses.map(\.name) == ["Hill"])
    }

    @Test("without a model or a profile, a call says why")
    func unavailable() async throws {
        await #expect(throws: TrainingServer.Unavailable.stillOpening) {
            _ = try await TrainingServer.context(of: { nil }, today: .now)
        }
        let blank = try await model(sex: .unspecified)
        await #expect(throws: TrainingServer.Unavailable.noProfile) {
            _ = try await TrainingServer.context(of: { blank }, today: .now)
        }
    }

    @Test("a tool call is written to the log, which can be read and cleared (KIT-23)")
    func callLog() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = ToolCallLog(file: folder.appending(path: "calls.json"))
        let server = TrainingServer(
            secrets: MemorySecrets(), port: 0, defaults: try defaults(enabled: false), log: log)
        let mcp = TrainingServer.mcpServer(model: { nil }, log: log)
        _ = await mcp.handle(
            Data(
                #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_races","arguments":{"from":"2026-01-01","to":"2026-02-01"}}}"#
                    .utf8))
        let call = try #require(await server.recentCalls().first)
        #expect(call.tool == "list_races" && !call.succeeded)
        #expect(call.argumentSummary == "from 2026-01-01 · to 2026-02-01")
        #expect(call.outcomeSummary == "Failed, nothing sent")
        await server.clearCalls()
        #expect(await server.recentCalls().isEmpty)
    }

    @Test("a request that got data says how much was sent (KIT-23)")
    func sentSummary() {
        let call = ToolCall(date: .now, tool: "get_athlete_profile", arguments: [:], succeeded: true, resultBytes: 2_000)
        #expect(call.argumentSummary.isEmpty)
        #expect(call.outcomeSummary == "Sent \(2_000.formatted(.byteCount(style: .file)))")
    }
}
#endif
