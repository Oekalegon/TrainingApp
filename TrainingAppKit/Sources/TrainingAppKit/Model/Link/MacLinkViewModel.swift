import Foundation
import Observation
import TrainingCore

/// The Mac's side of the direct link (MAC-102, MAC-103): the pairing code, looking for the iPhone, and
/// what came in.
@Observable
@MainActor
public final class MacLinkViewModel {
    /// The Mac's pairing as it is stored.
    private struct Pairing: Codable {
        var code: String
        /// Whether an iPhone has connected with the code.
        var isConfirmed: Bool
    }

    /// The code to type on the iPhone; `nil` once an iPhone is paired.
    public private(set) var code: String?
    public private(set) var isPaired = false
    /// Workouts received in the session under way; `nil` when none is.
    public private(set) var receiving: Int?
    /// Map blocks sent to the iPhone in the session under way (MVP4-106).
    public private(set) var sentMapBlocks = 0
    /// When the last upload ended well.
    public private(set) var lastUpload: Date?
    public private(set) var errorMessage: String?
    /// Whether looking for the iPhone has stopped and ``start()`` would try again.
    public var canRetry: Bool { search == nil && errorMessage != nil }
    private var isBlocked = false
    private let now: @MainActor () -> Date

    /// Starts looking for the iPhone with a pairing's key.
    typealias MakeSearch = @MainActor (
        _ key: Data, _ onProblem: @escaping @Sendable (LinkSearchProblem?) -> Void,
        _ onChannel: @escaping @Sendable (any LinkChannel) async -> Void
    ) -> any LinkSearching

    /// The default that keeps when a session with the iPhone last ended well, for the Training server (KIT-25). Such a
    /// session may only have compared: it doesn't say that the Mac has everything.
    nonisolated static let lastLinkedKey = "macLinkLastLinked"

    private let defaults: UserDefaults?
    private let secrets: any LinkSecretStoring
    private let receiver: LinkReceiver
    private let makeSearch: MakeSearch
    private let onChange: @MainActor (LinkReceiver.Summary) async -> Void
    private var pairing: Pairing?
    private var search: (any LinkSearching)?
    private var isBusy = false

    /// - Parameters:
    ///   - defaults: Where the time of the last good session is kept; `nil` keeps none.
    ///   - onChange: A session changed what the Mac has, or asked for maps; called once when it ends.
    init(
        secrets: any LinkSecretStoring, receiver: LinkReceiver,
        makeSearch: @escaping MakeSearch = { BonjourLinkSearch(key: $0, onProblem: $1, onChannel: $2) },
        onChange: @escaping @MainActor (LinkReceiver.Summary) async -> Void = { _ in },
        now: @escaping @MainActor () -> Date = { .now }, defaults: UserDefaults? = nil
    ) {
        self.defaults = defaults
        self.secrets = secrets
        self.receiver = receiver
        self.makeSearch = makeSearch
        self.now = now
        self.onChange = onChange
    }

    /// Reads the pairing, making a code the first time, and starts looking for the iPhone. Does nothing
    /// when already looking.
    public func start() async {
        guard search == nil, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let current: Pairing
            if let data = try secrets.read(), let stored = try? JSONDecoder().decode(Pairing.self, from: data) {
                current = stored
            } else {
                current = Pairing(code: LinkPairingCode.generate().value, isConfirmed: false)
                try secrets.write(JSONEncoder().encode(current))
            }
            try await look(with: current)
            errorMessage = nil
        } catch {
            errorMessage = "The iPhone can't be looked for: \(error.localizedDescription)"
        }
    }

    /// Forgets the paired iPhone: a new code, which it doesn't have. What was received stays.
    public func unpair() async {
        search?.stop()
        search = nil
        do {
            try secrets.write(nil)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        pairing = nil
        code = nil
        isPaired = false
        await start()
    }

    private func look(with pairing: Pairing) async throws {
        guard let typed = LinkPairingCode(typed: pairing.code) else { throw LinkError.unexpectedMessage }
        let key = await Task.detached { typed.key() }.value
        self.pairing = pairing
        isPaired = pairing.isConfirmed
        code = pairing.isConfirmed ? nil : typed.formatted
        search = makeSearch(
            key,
            { [weak self] problem in
                Task { await self?.searchChanged(problem) }
            },
            { [weak self] channel in
                await self?.serve(channel, code: pairing.code)
            }
        )
    }

    func searchChanged(_ problem: LinkSearchProblem?) {
        switch problem {
        case .blocked:
            isBlocked = true
            errorMessage = LinkError.noPermission.localizedDescription
        case .stopped(let reason):
            search?.stop()
            search = nil
            errorMessage = "The iPhone can't be looked for: \(reason)"
        case nil:
            if isBlocked { errorMessage = nil }
            isBlocked = false
        }
    }

    /// One connection of the paired iPhone. One at a time: a second one is closed at once.
    private func serve(_ channel: any LinkChannel, code connectedCode: String) async {
        // A connection made just before unpairing doesn't count.
        guard receiving == nil, var current = pairing, current.code == connectedCode else { return }
        receiving = 0
        sentMapBlocks = 0
        if !current.isConfirmed {
            current.isConfirmed = true
            pairing = current
            isPaired = true
            code = nil
            try? secrets.write(JSONEncoder().encode(current))
        }
        let total = LinkSummaryBox()
        do {
            try await receiver.serve(channel) { [weak self] summary in
                total.set(summary)
                await self?.show(summary)
            }
            if total.value.changedSomething { lastUpload = now() }
            // Also a session that brought nothing: the Mac then knows there was nothing newer.
            defaults?.set(now(), forKey: Self.lastLinkedKey)
            errorMessage = nil
        } catch {
            errorMessage = "The upload broke off: \(error.localizedDescription) The iPhone sends the rest next time."
        }
        receiving = nil
        if total.value.changesWhatIsShown || !total.value.wantedBlocks.isEmpty { await onChange(total.value) }
    }

    private func show(_ summary: LinkReceiver.Summary) {
        receiving = summary.received
        sentMapBlocks = summary.sentMapBlocks
    }
}
