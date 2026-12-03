import Foundation
import Network
import OSLog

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
    ///   - onFailure: Looking stopped working.
    ///   - onChannel: Connected to the paired iPhone; the channel is closed when this returns.
    init(
        key: Data,
        onFailure: @escaping @Sendable (Error) -> Void,
        onChannel: @escaping @Sendable (any LinkChannel) async -> Void
    ) {
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        browser = NWBrowser(for: .bonjour(type: NetworkLinkChannel.serviceType, domain: nil), using: parameters)
        browser.stateUpdateHandler = { state in
            Self.logger.info("Looking for the iPhone: \(String(describing: state), privacy: .public)")
            if case .failed(let error) = state { onFailure(error) }
        }
        browser.browseResultsChangedHandler = { _, changes in
            for change in changes {
                guard case .added(let result) = change else { continue }
                Task {
                    do {
                        let channel = try await NetworkLinkChannel.connect(to: result.endpoint, key: key)
                        await onChannel(channel)
                        channel.close()
                    } catch {
                        Self.logger.error("Connecting to an iPhone failed: \(String(describing: error), privacy: .public)")
                    }
                }
            }
        }
        browser.start(queue: Self.queue)
    }

    func stop() {
        browser.cancel()
    }
}
