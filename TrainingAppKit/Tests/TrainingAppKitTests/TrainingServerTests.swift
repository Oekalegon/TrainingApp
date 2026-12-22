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

    private func call(_ server: TrainingServer, tool: String, port: UInt16) async throws -> String {
        let deliver = ForwardingServer.http(
            url: URL(string: "http://127.0.0.1:\(port)/mcp")!, token: try server.token(), timeout: 10)
        let message = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(tool)","arguments":{}}}"#
        return String(decoding: try await deliver(Data(message.utf8)) ?? Data(), as: UTF8.self)
    }

    @Test("switched off, it does not listen or make a token")
    func off() async throws {
        let secrets = MemorySecrets()
        let server = TrainingServer(secrets: secrets, port: 0, isEnabled: { false })
        await server.startIfEnabled { nil }
        #expect(server.state == .off)
        #expect(try secrets.read() == nil)
    }

    @Test("switched on, it answers with the profile the app runs on, and stops")
    func serves() async throws {
        let model = try await model()
        let server = TrainingServer(secrets: MemorySecrets(), port: 0, isEnabled: { true })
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
        let server = TrainingServer(secrets: MemorySecrets(), port: 0, isEnabled: { true })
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

    @Test("the token is long, random and kept")
    func token() throws {
        let server = TrainingServer(secrets: MemorySecrets(), port: 0, isEnabled: { true })
        let other = TrainingServer(secrets: MemorySecrets(), port: 0, isEnabled: { true })
        let token = try server.token()
        #expect(try token.count == 43 && token == server.token() && token != other.token())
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
}
#endif
