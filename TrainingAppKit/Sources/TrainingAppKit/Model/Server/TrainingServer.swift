#if os(macOS)
import Foundation
import Observation
import os
import TrainingCore
import TrainingTools
import TrainingToolsMCP

/// The server inside the Mac app that Claude reads the training data from (KIT-14, TrainingKit's
/// `docs/design/training-mcp-server.md`): TrainingKit's listener on `127.0.0.1`, with the read tools on the app's
/// own model.
///
/// Off unless ``enabledKey`` is set in the app's defaults; the preference that sets it is KIT-18.
@Observable
@MainActor
final class TrainingServer {
    enum State: Equatable {
        case off
        case running(port: UInt16)
        case failed(String)
    }

    /// The default that switches the server on.
    static let enabledKey = "trainingServerEnabled"

    private(set) var state = State.off
    private let secrets: any LinkSecretStoring
    private let port: UInt16
    private let isEnabled: () -> Bool
    private(set) var listener: LocalMCPServer?
    private var isStarting = false

    private static let logger = Logger(subsystem: "TrainingApp", category: "Server")

    init(secrets: any LinkSecretStoring, port: UInt16, isEnabled: @escaping () -> Bool) {
        self.secrets = secrets
        self.port = port
        self.isEnabled = isEnabled
    }

    /// The app's server: its token in the Keychain, on the port the shim looks for.
    static func app() -> TrainingServer {
        TrainingServer(
            secrets: KeychainLinkSecrets(account: "mcp", service: "org.oekalegon.trainingapp.server"),
            port: LocalMCPServer.defaultPort,
            isEnabled: { UserDefaults.standard.bool(forKey: enabledKey) }
        )
    }

    /// Starts listening if the server is switched on and not running yet. A failure is kept in ``state``.
    ///
    /// - Parameter model: The model the app shows now, asked at every tool call; `nil` while there is none.
    func startIfEnabled(model: @escaping @MainActor @Sendable () -> TrainingModel?) async {
        guard isEnabled(), listener == nil, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        do {
            let handler = MCPHTTPHandler(server: Self.mcpServer(model: model), token: try token())
            let listener = LocalMCPServer(handler: handler, port: port)
            // Set before starting, so that a failure reported straight away is known to be this listener's.
            self.listener = listener
            let port = try await listener.start { [weak self] error in
                Task { @MainActor in self?.listenerStopped(listener, error) }
            }
            guard self.listener === listener else { return }
            state = .running(port: port)
        } catch {
            listener = nil
            Self.logger.error("The Training server didn't start: \(error.localizedDescription, privacy: .public)")
            state = .failed(error.localizedDescription)
        }
    }

    /// Records that the system ended `stopped` after it started; the next ``startIfEnabled(model:)`` starts afresh.
    func listenerStopped(_ stopped: LocalMCPServer, _ error: any Error) {
        guard listener === stopped else { return }
        listener = nil
        Self.logger.error("The Training server stopped: \(error.localizedDescription, privacy: .public)")
        state = .failed(error.localizedDescription)
    }

    /// Stops listening and drops open connections.
    func stop() async {
        await listener?.stop()
        listener = nil
        state = .off
    }

    /// The bearer token clients send, made on first use and kept in the Keychain.
    func token() throws -> String {
        if let stored = try secrets.read(), let token = String(data: stored, encoding: .utf8), !token.isEmpty {
            return token
        }
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        // Base64 without the characters a shell or a config file would need quoting for.
        let token = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        try secrets.write(Data(token.utf8))
        return token
    }

    /// The read tools on the model `model` gives.
    static func mcpServer(model: @escaping @MainActor @Sendable () -> TrainingModel?) -> MCPServer {
        MCPServer(
            registry: .trainingReadTools(),
            info: .init(
                name: "training",
                instructions: "The athlete's own training data, read from their Mac. Use the tools for every figure; "
                    + "do not calculate load or fitness yourself. Workouts reach the Mac only when the iPhone app sends "
                    + "them, so the latest days may be missing."
            ),
            context: { try await context(of: model, today: .now) }
        )
    }

    /// What one tool call reads.
    static func context(
        of model: @MainActor @Sendable () -> TrainingModel?, today: Date
    ) async throws -> ToolContext {
        guard let (stores, athlete) = await MainActor.run(body: { model().map { ($0.stores, $0.athlete) } }) else {
            throw Unavailable.stillOpening
        }
        // The blank profile the Mac runs on before the iPhone's arrived would answer with made-up thresholds.
        guard athlete.sex != .unspecified || !athlete.heartRateZoneHistory.isEmpty else { throw Unavailable.noProfile }
        var reading = stores
        reading.athleteStore = FixedAthleteStore(athlete: athlete)
        // Only the tools that change a plan use the sandbox, and none is served yet, so it reads as little as it can.
        // KIT-20 keeps one for the session instead.
        let sandbox = try await PlanSandbox(snapshotOf: reading, range: today...today)
        return ToolContext(stores: reading, sandbox: sandbox, today: today, athlete: athlete)
    }

    enum Unavailable: LocalizedError {
        case stillOpening
        case noProfile

        var errorDescription: String? {
            switch self {
            case .stillOpening: "Training is still opening its data. Try again in a moment."
            case .noProfile:
                "This Mac has no athlete profile yet. Link the iPhone with Training on the Mac to send it over."
            }
        }
    }
}

/// The profile the app runs on, which on the Mac is the iPhone's and not the one in the synced store (MAC-103).
private struct FixedAthleteStore: AthleteStore {
    let athlete: AthleteProfile

    func athleteProfile() async throws -> AthleteProfile? { athlete }

    /// The server only reads.
    func save(_ profile: AthleteProfile) async throws { throw CocoaError(.featureUnsupported) }

    func importAnchor() async throws -> ImportAnchor? { nil }

    func saveImportAnchor(_ anchor: ImportAnchor?) async throws { throw CocoaError(.featureUnsupported) }
}
#endif
