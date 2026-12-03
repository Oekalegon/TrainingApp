import Foundation
import Network

/// The iPhone's side of finding each other (MAC-102): advertises a service on the local network and hands
/// over the connections the Mac makes with the right key.
///
/// The iPhone is the one that advertises: a Mac may be set not to announce anything
/// (`NoMulticastAdvertisements`), but it can always look.
final class LinkListener: Sendable {
    private let listener: NWListener
    private static let queue = DispatchQueue(label: "org.oekalegon.trainingapp.link.listener")

    /// - Parameters:
    ///   - key: The pairing's key.
    ///   - serviceName: The name advertised; `nil` leaves Bonjour out, for tests that connect to the port.
    ///   - onState: The listener's state changed.
    ///   - onFailedHandshake: A device connected and didn't have the key.
    ///   - onChannel: A paired device connected; the receiver of the channel closes it.
    init(
        key: Data, serviceName: String? = nil,
        onState: @escaping @Sendable (NWListener.State) -> Void = { _ in },
        onFailedHandshake: @escaping @Sendable () -> Void = {},
        onChannel: @escaping @Sendable (any LinkChannel) async -> Void
    ) throws {
        listener = try NWListener(using: NetworkLinkChannel.parameters(key: key))
        if let serviceName {
            listener.service = NWListener.Service(name: serviceName, type: NetworkLinkChannel.serviceType)
        }
        listener.stateUpdateHandler = onState
        listener.newConnectionHandler = { connection in
            Task {
                do {
                    await onChannel(try await NetworkLinkChannel.accept(connection))
                } catch {
                    onFailedHandshake()
                }
            }
        }
    }

    func start() {
        listener.start(queue: Self.queue)
    }

    /// Starts and waits until listening, for tests that connect to the port.
    func startAndWaitForPort() async throws -> UInt16 {
        start()
        for _ in 0..<200 {
            if case .ready = listener.state, let port = listener.port?.rawValue, port != 0 { return port }
            if case .failed(let error) = listener.state { throw error }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw LinkError.timedOut
    }

    /// Stops listening; connections already made stay open.
    func stop() {
        listener.cancel()
    }
}
