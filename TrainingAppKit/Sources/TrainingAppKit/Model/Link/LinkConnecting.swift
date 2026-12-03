import dnssd
import Foundation
import Network
import OSLog
import Synchronization

/// How the iPhone gets a connection with the paired Mac (MAC-102).
protocol LinkConnecting: Sendable {
    /// - Throws: ``LinkError/notFound`` when no Mac connects, ``LinkError/noPermission`` when this device
    ///   may not use the local network, ``LinkError/refused`` when only a device without the key tried.
    func connect(key: Data) async throws -> any LinkChannel
}

/// Advertises this iPhone through Bonjour and waits for the Mac to connect.
struct AdvertisingLinkConnector: LinkConnecting {
    /// Long enough to answer iOS's local-network question the first time.
    var waitTime: Duration = .seconds(20)
    private static let logger = Logger(subsystem: "org.oekalegon.trainingapp", category: "link")

    func connect(key: Data) async throws -> any LinkChannel {
        let (channels, arrivals) = AsyncStream<any LinkChannel>.makeStream()
        let wasRefused = Mutex(false)
        let isDenied = Mutex(false)
        // A new name every time: the Mac connects to each name once.
        let name = "iphone-\(UUID().uuidString.prefix(8))"
        let listener = try LinkListener(
            key: key, serviceName: name,
            onState: { state in
                Self.logger.info("Waiting for the Mac: \(String(describing: state), privacy: .public)")
                switch state {
                case .waiting(.dns(let code)), .failed(.dns(let code)):
                    isDenied.withLock { $0 = code == kDNSServiceErr_PolicyDenied }
                case .failed:
                    arrivals.finish()
                case .ready:
                    isDenied.withLock { $0 = false }
                default:
                    break
                }
            },
            onFailedHandshake: {
                Self.logger.error("A device connected without the pairing's key")
                wasRefused.withLock { $0 = true }
            },
            onChannel: { channel in
                // Too late: nobody waits for it any more.
                if case .terminated = arrivals.yield(channel) { channel.close() }
            }
        )
        let deadline = Task {
            try await Task.sleep(for: waitTime)
            arrivals.finish()
        }
        defer {
            deadline.cancel()
            listener.stop()
            arrivals.finish()
        }
        listener.start()
        var iterator = channels.makeAsyncIterator()
        if let channel = await iterator.next() {
            // Another Mac that got in at the same moment is let go.
            arrivals.finish()
            while let extra = await iterator.next() { extra.close() }
            return channel
        }
        try Task.checkCancellation()
        if wasRefused.withLock({ $0 }) { throw LinkError.refused }
        throw isDenied.withLock({ $0 }) ? LinkError.noPermission : LinkError.notFound
    }
}
