#if os(macOS)
import Foundation
import Observation
import os
import TrainingCore
import TrainingTools
import TrainingToolsMCP

/// The server inside the Mac app that Claude reads the training data from (KIT-14, TrainingKit's
/// `docs/design/training-mcp-server.md`): TrainingKit's listener on `127.0.0.1`, with the read tools on the app's
/// own model, the tools that draft a plan for the athlete to approve (KIT-20, ``DraftSession``), and the tools that add
/// and change races, which save at once (APP-79, ``ModelRaceStore``).
///
/// Off unless switched on in the app's Settings (KIT-18, ``ServerSettingsView``). Changes are applied one at a time, in
/// the order they were asked for, so switching quickly cannot leave a listener behind.
@Observable
@MainActor
final class TrainingServer {
    enum State: Equatable {
        case off
        case starting
        case running(port: UInt16)
        case failed(String)
    }

    /// The default that switches the server on.
    static let enabledKey = "trainingServerEnabled"
    /// The default that records that the athlete has read what switching on means.
    static let consentKey = "trainingServerConsented"

    typealias ModelProvider = @MainActor @Sendable () -> TrainingModel?

    private(set) var state = State.off
    /// Whether the server is switched on; it is listening only once ``state`` says so.
    private(set) var isEnabled: Bool
    /// Whether switching on still has to be explained.
    private(set) var needsConsent: Bool
    private(set) var listener: LocalMCPServer?
    /// What Claude drafts.
    let drafts = DraftSession()
    private let secrets: any LinkSecretStoring
    private let port: UInt16
    private let defaults: UserDefaults
    /// What clients asked for (KIT-23); `nil` keeps no log.
    private let log: ToolCallLog?
    /// The model the app shows; `nil` until the stores are open, and nothing listens before that.
    private var model: ModelProvider?
    private var storesChanged: @MainActor @Sendable () async -> Void = {}
    private var lastChange: Task<Void, Never>?

    private static let logger = Logger(subsystem: "TrainingApp", category: "Server")

    init(secrets: any LinkSecretStoring, port: UInt16, defaults: UserDefaults, log: ToolCallLog? = nil) {
        self.log = log
        self.secrets = secrets
        self.port = port
        self.defaults = defaults
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        needsConsent = !defaults.bool(forKey: Self.consentKey)
    }

    /// The app's server: its token in the Keychain, on the port the shim looks for.
    static func app() -> TrainingServer {
        TrainingServer(
            secrets: KeychainLinkSecrets(account: "mcp", service: "org.oekalegon.trainingapp.server"),
            port: LocalMCPServer.defaultPort,
            defaults: .standard,
            log: ToolCallLog(file: .applicationSupportDirectory.appending(path: "TrainingServer/tool-calls.json"))
        )
    }

    /// Starts listening if the server is switched on and not running yet. A failure is kept in ``state``.
    ///
    /// - Parameters:
    ///   - model: The model the app shows now, asked at every tool call; `nil` while there is none.
    ///   - storesChanged: Called after a client saved a race or a course, so that what is shown can be read again.
    func startIfEnabled(model: @escaping ModelProvider, storesChanged: @escaping @MainActor @Sendable () async -> Void = {}) async {
        self.model = model
        self.storesChanged = storesChanged
        await change { await $0.start() }
    }

    /// Switches the server on or off and remembers it. Off drops the open connections.
    func setEnabled(_ enabled: Bool) async {
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        if enabled {
            needsConsent = false
            defaults.set(true, forKey: Self.consentKey)
        }
        await change { server in
            if server.isEnabled {
                await server.start()
            } else {
                await server.stopListening()
                await server.drafts.discard()
            }
        }
    }

    /// What Settings says about the server.
    ///
    /// - Parameter dataFailed: Whether the app couldn't open its data, so that nothing will start the server.
    func statusText(dataFailed: Bool) -> String {
        switch state {
        case .off where !isEnabled: "Off"
        case .off where dataFailed: "Not running: Training couldn't open its data"
        case .off: "Starts once Training has opened its data"
        case .starting: "Starting…"
        case .running(let port): "On, at 127.0.0.1 port \(port)"
        case .failed(let message): message
        }
    }

    /// Stops listening and drops open connections, leaving the switch as it is.
    func stop() async {
        await change { await $0.stopListening() }
    }

    /// The calls clients made, newest first; empty when there is no log.
    func recentCalls() async -> [ToolCall] { await log?.entries() ?? [] }

    /// Forgets the calls made so far.
    func clearCalls() async { await log?.clear() }

    /// Replaces the token. A running server restarts, so clients with the old one are disconnected and refused.
    ///
    /// - Returns: The new token.
    /// - Throws: When the Keychain can't be written; the old token then stays in use.
    @discardableResult
    func regenerateToken() async throws -> String {
        let token = try newToken()
        await change { server in
            guard server.listener != nil else { return }
            await server.stopListening()
            await server.start()
        }
        return token
    }

    private func change(_ apply: @escaping @MainActor (TrainingServer) async -> Void) async {
        let previous = lastChange
        let next = Task {
            await previous?.value
            await apply(self)
        }
        lastChange = next
        await next.value
    }

    private func start() async {
        guard isEnabled, listener == nil, let model else { return }
        state = .starting
        do {
            let server = Self.mcpServer(model: model, drafts: drafts, log: log, lastPhoneLink: { [defaults] in
                defaults.object(forKey: MacLinkViewModel.lastLinkedKey) as? Date
            }, storesChanged: storesChanged)
            let handler = MCPHTTPHandler(server: server, token: try token())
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

    /// Records that the system ended `stopped` after it started; switching off and on again starts afresh.
    func listenerStopped(_ stopped: LocalMCPServer, _ error: any Error) {
        guard listener === stopped else { return }
        listener = nil
        Self.logger.error("The Training server stopped: \(error.localizedDescription, privacy: .public)")
        state = .failed(error.localizedDescription)
    }

    private func stopListening() async {
        await listener?.stop()
        listener = nil
        state = .off
    }

    /// The bearer token clients send, made on first use and kept in the Keychain.
    func token() throws -> String {
        if let stored = try secrets.read(), let token = String(data: stored, encoding: .utf8), !token.isEmpty {
            return token
        }
        return try newToken()
    }

    private func newToken() throws -> String {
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

    /// The read, draft, race and course tools on the model `model` gives.
    static func mcpServer(
        model: @escaping @MainActor @Sendable () -> TrainingModel?, drafts: DraftSession = DraftSession(),
        log: ToolCallLog? = nil,
        lastPhoneLink: @escaping @MainActor @Sendable () -> Date? = { nil },
        storesChanged: @escaping @MainActor @Sendable () async -> Void = {}
    ) -> MCPServer {
        var registry = ToolRegistry.trainingTools()
        registry.registerRaceWriteTools()
        registry.registerCourseWriteTools()
        return MCPServer(
            registry: registry,
            info: .init(
                name: "training",
                instructions: "The athlete's own training data, read from their Mac. Use the tools for every figure; "
                    + "do not calculate load or fitness yourself. Workouts reach the Mac only when the iPhone app sends "
                    + "them, so the latest days may be missing: check dataAsOf in the results, and say how current the data "
                    + "is before judging recent days. A link with the iPhone doesn't prove that everything was sent. "
                    + "You can draft changes to the plan; the plan doesn't change until the athlete approves the draft in "
                    + "the Mac app, so say that it waits there, and never that the plan has changed. The read tools keep "
                    + "showing the approved plan; diff_sandbox shows the draft. Races and courses are the exception: add_race, "
                    + "update_race, rename_course, cut_course, create_course_from_activity and set_template_course save "
                    + "at once, without approval, and no tool deletes a race or a course. Use them only when the athlete "
                    + "asks, and say what was saved. The course and test segment of a planned workout are part of the draft."
            ),
            onCall: { call in
                await log?.record(call)
                await drafts.update(on: await model())
                // A course tool saves through the model, which leaves what the calendar read for itself.
                if call.succeeded, Self.courseWrites.contains(call.tool) { await storesChanged() }
            },
            context: {
                try await context(
                    of: model, drafts: drafts, today: .now, lastPhoneLink: await lastPhoneLink(), storesChanged: storesChanged)
            }
        )
    }

    /// The tools that save a course or a template's default course at once.
    nonisolated private static let courseWrites: Set<String> = [
        RenameCourseTool.name, CutCourseTool.name, CreateCourseFromActivityTool.name, SetTemplateCourseTool.name,
    ]

    /// What one tool call reads.
    static func context(
        of model: @MainActor @Sendable () -> TrainingModel?, drafts: DraftSession = DraftSession(), today: Date,
        lastPhoneLink: Date? = nil,
        storesChanged: @escaping @MainActor @Sendable () async -> Void = {}
    ) async throws -> ToolContext {
        guard let (model, stores, athlete) = await MainActor.run(body: { model().map { ($0, $0.stores, $0.athlete) } }) else {
            throw Unavailable.stillOpening
        }
        // The blank profile the Mac runs on before the iPhone's arrived would answer with made-up thresholds.
        guard athlete.sex != .unspecified || !athlete.heartRateZoneHistory.isEmpty else { throw Unavailable.noProfile }
        var reading = stores
        reading.athleteStore = FixedAthleteStore(athlete: athlete)
        let sandbox = try await drafts.sandbox(on: reading, today: today)
        reading.raceStore = ModelRaceStore(base: stores.raceStore, model: model, onSave: storesChanged)
        return ToolContext(
            stores: reading, sandbox: sandbox, today: today, athlete: athlete, lastPhoneLink: lastPhoneLink,
            courses: model)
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

    /// The server never saves the profile.
    func save(_ profile: AthleteProfile) async throws { throw CocoaError(.featureUnsupported) }

    func importAnchor() async throws -> ImportAnchor? { nil }

    func saveImportAnchor(_ anchor: ImportAnchor?) async throws { throw CocoaError(.featureUnsupported) }
}
#endif
