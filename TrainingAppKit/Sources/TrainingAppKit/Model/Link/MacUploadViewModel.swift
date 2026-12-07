import Foundation
import Observation
import TrainingCore

/// The iPhone's side of the direct link (MAC-102, MAC-103): pairing with the Mac, and sending it the
/// completed workouts when the athlete agrees.
///
/// Each time the app is opened it looks for the paired Mac. If the Mac lacks something, the athlete is
/// asked (``question``), unless they chose to upload without asking. "Not now" holds until the app is
/// opened again.
@Observable
@MainActor
public final class MacUploadViewModel {
    /// What the link is doing, or how it last ended.
    public enum Status: Equatable, Sendable {
        case idle
        case searching
        case uploading(sent: Int, total: Int)
        case upToDate(Date)
        case failed(String)
    }

    /// What the athlete is asked about.
    public struct Question: Identifiable, Equatable, Sendable {
        public let id = UUID()
        /// New and changed workouts.
        public let workouts: Int
        /// Workouts to remove from the Mac.
        public let removals: Int
        public let sendsProfile: Bool
    }

    private static let automaticKey = "macUploadsWithoutAsking"
    /// Removing more workouts than this from the Mac is asked about, also when uploading without asking:
    /// an iPhone set up anew, with only part of its history, mustn't empty the Mac unnoticed.
    static let removalsWithoutAsking = 20

    public private(set) var isPaired = false
    public private(set) var status = Status.idle
    public var question: Question?
    public var uploadsWithoutAsking: Bool {
        didSet { defaults.set(uploadsWithoutAsking, forKey: Self.automaticKey) }
    }

    public var isBusy: Bool {
        switch status {
        case .searching, .uploading: true
        default: false
        }
    }

    private let secrets: any LinkSecretStoring
    private let connector: any LinkConnecting
    private let sender: LinkSender
    private let defaults: UserDefaults
    private var key: Data?
    /// Set by "Not now"; cleared when the app goes to the background.
    private var wasDeclined = false
    private var isWorking = false
    /// A check was asked for while another exchange ran; it follows.
    private var isCheckRequested = false

    public var isUploading: Bool {
        if case .uploading = status { return true }
        return false
    }

    init(
        secrets: any LinkSecretStoring, connector: any LinkConnecting, sender: LinkSender, defaults: UserDefaults = .standard
    ) {
        self.secrets = secrets
        self.connector = connector
        self.sender = sender
        self.defaults = defaults
        uploadsWithoutAsking = defaults.bool(forKey: Self.automaticKey)
        isPaired = (try? secrets.read()) != nil
    }

    /// Pairs with the Mac showing `typed`: connects once to prove the code right, then keeps the key.
    ///
    /// - Returns: Whether pairing worked.
    @discardableResult
    public func pair(code typed: String, asOf today: Date = .now) async -> Bool {
        guard let code = LinkPairingCode(typed: typed) else {
            status = .failed("The code has \(LinkPairingCode.length) letters and digits, as the Mac shows it.")
            return false
        }
        let paired = await work {
            let key = await Task.detached { code.key() }.value
            let pending = try await session(key: key) { try await current(asOf: today).check($0) }
            try secrets.write(key)
            self.key = key
            isPaired = true
            return pending
        }
        guard let paired else { return false }
        await offer(paired, asOf: today)
        return true
    }

    /// Forgets the Mac. What it received stays on it.
    public func forget() {
        guard !isWorking else { return }
        do {
            try secrets.write(nil)
            key = nil
            isPaired = false
            question = nil
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Looks for the Mac and, if it lacks something, uploads or asks. Called when the app is opened and
    /// when new workouts have arrived. Says nothing when the Mac isn't there.
    public func check(asOf today: Date = .now) async {
        guard isPaired, !wasDeclined, question == nil else { return }
        // Workouts may have arrived since the running exchange compared: look again after it.
        guard !isWorking else {
            isCheckRequested = true
            return
        }
        isCheckRequested = false
        let pending = await work(quietIfAway: true) {
            let key = try storedKey()
            return try await session(key: key) { try await current(asOf: today).check($0) }
        }
        if let pending { await offer(pending, asOf: today) }
        await checkAgainIfRequested(asOf: today)
    }

    /// The athlete answered "Not now": asked again the next time the app is opened.
    public func decline() {
        question = nil
        wasDeclined = true
    }

    /// The app left the screen.
    public func appWasClosed() {
        wasDeclined = false
    }

    /// Sends the Mac everything it lacks. A question stays up while this runs, and when it fails.
    public func upload(asOf today: Date = .now) async {
        guard isPaired else { return }
        let sent: LinkSender.Pending? = await work {
            let key = try storedKey()
            return try await session(key: key) { channel in
                try await current(asOf: today).upload(channel) { [weak self] sent, total in
                    await self?.show(sent: sent, of: total)
                }
            }
        }
        guard sent != nil else { return }
        status = .upToDate(today)
        question = nil
        await checkAgainIfRequested(asOf: today)
    }

    private func checkAgainIfRequested(asOf today: Date) async {
        guard isCheckRequested, !isWorking else { return }
        isCheckRequested = false
        await check(asOf: today)
    }

    private func offer(_ pending: LinkSender.Pending, asOf today: Date) async {
        if pending.isEmpty {
            status = .upToDate(today)
        } else if pending.isOnlyRoutes || (uploadsWithoutAsking && pending.removedIDs.count <= Self.removalsWithoutAsking) {
            await upload(asOf: today)
        } else {
            status = .idle
            question = Question(
                workouts: pending.activityIDs.count, removals: pending.removedIDs.count, sendsProfile: pending.sendsProfile
            )
        }
    }

    private func current(asOf today: Date) -> LinkSender {
        var sender = sender
        sender.asOf = today
        return sender
    }

    private func storedKey() throws -> Data {
        if let key { return key }
        guard let stored = try secrets.read() else { throw LinkError.refused }
        key = stored
        return stored
    }

    private func session<Value>(key: Data, _ body: (any LinkChannel) async throws -> Value) async throws -> Value {
        let channel = try await connector.connect(key: key)
        defer { channel.close() }
        return try await body(channel)
    }

    /// One exchange at a time, with its outcome in ``status``.
    private func work<Value>(quietIfAway: Bool = false, _ body: () async throws -> Value) async -> Value? {
        guard !isWorking else { return nil }
        isWorking = true
        defer { isWorking = false }
        status = .searching
        do {
            let value = try await body()
            status = .idle
            return value
        } catch LinkError.notFound where quietIfAway {
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
        return nil
    }

    private func show(sent: Int, of total: Int) {
        status = .uploading(sent: sent, total: total)
    }
}
