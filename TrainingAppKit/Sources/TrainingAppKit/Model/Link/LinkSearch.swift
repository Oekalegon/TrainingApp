import dnssd
import Foundation
import Network
import OSLog

/// What keeps the Mac from looking.
enum LinkSearchProblem: Sendable {
    /// The app may not use the local network; looking goes on, in case it is allowed.
    case blocked
    /// Looking stopped, for the reason given.
    case stopped(String)
}

/// The Mac looking for the iPhone (MAC-102), until stopped.
protocol LinkSearching: Sendable {
    func stop()
}

/// Watches Bonjour for iPhones and connects to each one that turns up. Only the paired one gets through
/// the handshake.
final class BonjourLinkSearch: LinkSearching {
    private let browser: NWBrowser
    private static let queue = DispatchQueue(label: "org.oekalegon.trainingapp.link.browser")
    private static let logger = Logger(subsystem: "org.oekalegon.trainingapp", category: "link")

    /// - Parameters:
    ///   - key: The pairing's key.
    ///   - onProblem: Looking is blocked or stopped; `nil` when it works again.
    ///   - onChannel: Connected to the paired iPhone; the channel is closed when this returns.
    init(
        key: Data,
        onProblem: @escaping @Sendable (LinkSearchProblem?) -> Void,
        onChannel: @escaping @Sendable (any LinkChannel) async -> Void
    ) {
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        browser = NWBrowser(for: .bonjour(type: NetworkLinkChannel.serviceType, domain: nil), using: parameters)
        browser.stateUpdateHandler = { state in
            Self.logger.info("Looking for the iPhone: \(String(describing: state), privacy: .public)")
            switch state {
            case .waiting(.dns(let code)) where code == kDNSServiceErr_PolicyDenied: onProblem(.blocked)
            case .failed(let error): onProblem(.stopped(error.localizedDescription))
            case .ready: onProblem(nil)
            default: break
            }
        }
        browser.browseResultsChangedHandler = { _, changes in
            for change in changes {
                guard case .added(let result) = change else { continue }
                Task {
                    guard let channel = await Self.connect(to: result.endpoint, key: key) else { return }
                    await onChannel(channel)
                    channel.close()
                }
            }
        }
        browser.start(queue: Self.queue)
    }

    func stop() {
        browser.cancel()
    }

    /// Connects, trying again after a failure that may pass: the iPhone waits for a while, and its name
    /// turns up only once.
    private static func connect(to endpoint: NWEndpoint, key: Data) async -> NetworkLinkChannel? {
        for attempt in 1...3 {
            do {
                return try await NetworkLinkChannel.connect(to: endpoint, key: key, connectTimeout: .seconds(5))
            } catch {
                logger.error("Connecting to an iPhone failed: \(String(describing: error), privacy: .public)")
                // Another pairing's key: trying again won't help.
                if error as? LinkError == .refused { return nil }
                if attempt < 3 { try? await Task.sleep(for: .seconds(1)) }
            }
        }
        return nil
    }
}
