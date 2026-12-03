import Foundation

/// One open connection between the iPhone and the Mac, carrying whole messages (MAC-102).
protocol LinkChannel: Sendable {
    func send(_ data: Data) async throws
    /// The next message. Throws when the connection ends or the other end stays silent too long.
    func receive() async throws -> Data
    func close()
}

extension LinkChannel {
    func send(_ message: LinkMessage) async throws {
        try await send(JSONEncoder().encode(message))
    }

    func receiveMessage() async throws -> LinkMessage {
        try JSONDecoder().decode(LinkMessage.self, from: try await receive())
    }
}
