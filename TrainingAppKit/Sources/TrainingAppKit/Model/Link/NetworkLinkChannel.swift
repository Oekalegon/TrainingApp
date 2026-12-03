import Foundation
import Network
import Security
import Synchronization

/// A ``LinkChannel`` over TLS with the pairing's key (MAC-102): each message is its length in four
/// bytes, then its bytes.
final class NetworkLinkChannel: LinkChannel {
    /// The Bonjour service the iPhone advertises; declared in both apps' `NSBonjourServices`.
    static let serviceType = "_training-link._tcp"
    /// Larger than any batch of workouts; a longer length means the stream is broken.
    private static let maximumMessageBytes = 128 * 1024 * 1024

    private let connection: NWConnection
    private let timeout: Duration
    private static let queue = DispatchQueue(label: "org.oekalegon.trainingapp.link")

    private init(connection: NWConnection, timeout: Duration) {
        self.connection = connection
        self.timeout = timeout
    }

    /// TLS 1.2 with a pre-shared key: only a device that has the pairing's key gets a connection, and
    /// everything on it is encrypted.
    static func parameters(key: Data) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let secret = key.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data("training-link".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, secret as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(
            tls.securityProtocolOptions, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!
        )
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    /// Connects to `endpoint`.
    ///
    /// - Throws: ``LinkError/refused`` when the handshake fails, ``LinkError/timedOut`` when nothing
    ///   answers in `connectTimeout`.
    static func connect(
        to endpoint: NWEndpoint, key: Data, connectTimeout: Duration = .seconds(10), timeout: Duration = .seconds(120)
    ) async throws -> NetworkLinkChannel {
        let channel = NetworkLinkChannel(connection: NWConnection(to: endpoint, using: parameters(key: key)), timeout: timeout)
        try await channel.start(within: connectTimeout)
        return channel
    }

    /// Takes a connection a listener accepted.
    static func accept(
        _ connection: NWConnection, connectTimeout: Duration = .seconds(10), timeout: Duration = .seconds(120)
    ) async throws -> NetworkLinkChannel {
        let channel = NetworkLinkChannel(connection: connection, timeout: timeout)
        try await channel.start(within: connectTimeout)
        return channel
    }

    private func start(within limit: Duration) async throws {
        let connection = connection
        try await withDeadline(limit) {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let isResumed = Mutex(false)
                connection.stateUpdateHandler = { state in
                    let result: Result<Void, Error>? = switch state {
                    case .ready: .success(())
                    case .failed(let error): .failure(Self.linkError(error))
                    // Waiting for the network or for the local-network permission goes on until the deadline;
                    // a failed handshake doesn't get better.
                    case .waiting(.tls): .failure(LinkError.refused)
                    case .cancelled: .failure(LinkError.connectionLost)
                    default: nil
                    }
                    guard let result else { return }
                    let isFirst = isResumed.withLock { resumed in
                        defer { resumed = true }
                        return !resumed
                    }
                    guard isFirst else { return }
                    if case .failure = result { connection.cancel() }
                    continuation.resume(with: result)
                }
                connection.start(queue: Self.queue)
            }
        }
    }

    private static func linkError(_ error: NWError) -> LinkError {
        if case .tls = error { return .refused }
        return .connectionLost
    }

    func send(_ data: Data) async throws {
        var length = UInt32(data.count).bigEndian
        let framed = Data(bytes: &length, count: 4) + data
        let connection = connection
        try await withDeadline(timeout) {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                connection.send(content: framed, completion: .contentProcessed { error in
                    if error == nil {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: LinkError.connectionLost)
                    }
                })
            }
        }
    }

    func receive() async throws -> Data {
        try await withDeadline(timeout) { [self] in
            let header = try await bytes(4)
            let length = header.reduce(0) { $0 << 8 | Int($1) }
            guard length > 0, length <= Self.maximumMessageBytes else { throw LinkError.unexpectedMessage }
            return try await bytes(length)
        }
    }

    private func bytes(_ count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, _ in
                if let data, data.count == count {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: LinkError.connectionLost)
                }
            }
        }
    }

    func close() {
        // Cancelled after what was sent has left.
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [connection] _ in
            connection.cancel()
        })
    }

    /// Runs `operation`, cancelling the connection (which ends the operation) if it takes longer than
    /// `limit`.
    private func withDeadline<Value: Sendable>(
        _ limit: Duration, _ operation: () async throws -> Value
    ) async throws -> Value {
        let didExpire = LinkDeadline()
        let connection = connection
        let timer = Task {
            try await Task.sleep(for: limit)
            didExpire.expire()
            connection.cancel()
        }
        defer { timer.cancel() }
        do {
            return try await withTaskCancellationHandler(operation: operation, onCancel: { connection.cancel() })
        } catch {
            if didExpire.hasExpired { throw LinkError.timedOut }
            throw error
        }
    }
}

/// Whether a deadline passed, shared between the timer and the waiting call.
private final class LinkDeadline: Sendable {
    private let expired = Mutex(false)
    var hasExpired: Bool { expired.withLock { $0 } }
    func expire() { expired.withLock { $0 = true } }
}
