import Foundation

/// Why talking to the other device failed.
enum LinkError: LocalizedError, Equatable {
    /// No Mac connected.
    case notFound
    /// This device may not use the local network.
    case noPermission
    /// A device was there, but the encrypted connection couldn't be made: the codes differ.
    case refused
    case connectionLost
    case timedOut
    /// The two apps don't speak the same version of the protocol.
    case versionMismatch
    case unexpectedMessage

    var errorDescription: String? {
        switch self {
        case .notFound: "The Mac wasn't found. Open Training on the Mac, on the same network as this iPhone."
        case .noPermission: "Training may not use your local network. Turn it on in Settings ▸ Privacy & Security ▸ Local Network, then try again."
        case .refused: "The Mac didn't accept the connection. Check the pairing code."
        case .connectionLost: "The connection with the other device was lost."
        case .timedOut: "The other device stopped answering."
        case .versionMismatch: "Update Training on both the iPhone and the Mac."
        case .unexpectedMessage: "The other device answered in an unexpected way."
        }
    }
}
