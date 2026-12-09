#if os(macOS)
import Foundation
import Network
import Synchronization

/// The Mac's own reasons to hold the building of map blocks back (MVP4-107): a metered connection (a phone's hotspot),
/// Low Data Mode, or too little free disk space. A region file can be more than a gigabyte, and a build needs room
/// beside it.
final class SystemMapBuildConditions: MapBuildConditions {
    /// Below this much free space nothing is downloaded or built.
    static let minimumFreeBytes: Int64 = 5_000_000_000

    struct Connection: Equatable {
        var isExpensive = false
        var isConstrained = false
    }

    /// A folder on the volume the maps are kept on.
    private let folder: URL
    private let monitor = NWPathMonitor()
    /// `nil` until the monitor has reported the first time: until then nothing is built, so that a Mac that starts on
    /// a phone's hotspot doesn't download before the hotspot is known.
    private let connection = Mutex<Connection?>(nil)

    init(folder: URL) {
        self.folder = folder
    }

    /// Starts listening to the network. `onChange` is called when the connection changes, the first report included,
    /// so that a pause can end.
    func start(onChange: @escaping @Sendable () -> Void) {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let new: Connection? = Connection(isExpensive: path.isExpensive, isConstrained: path.isConstrained)
            // A named parameter: Swift 6.3 (CI's Xcode 26.6) doesn't take `$0` inside a `defer`.
            let changed = connection.withLock { current in
                let changed = current != new
                current = new
                return changed
            }
            if changed { onChange() }
        }
        monitor.start(queue: DispatchQueue(label: "SystemMapBuildConditions"))
    }

    deinit { monitor.cancel() }

    func pauseReason() async -> String? {
        let network = connection.withLock { $0 }
        let free = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
        return Self.reason(connection: network, freeBytes: free)
    }

    /// - Parameters:
    ///   - connection: `nil` while it isn't known yet.
    ///   - freeBytes: `nil` when it can't be read: then it doesn't hold the build back.
    static func reason(connection: Connection?, freeBytes: Int64?) -> String? {
        guard let connection else { return "Building maps waits until the network connection is known." }
        if connection.isExpensive { return "Building maps waits for a connection that isn't metered." }
        if connection.isConstrained { return "Building maps waits while Low Data Mode is on." }
        if let freeBytes, freeBytes < minimumFreeBytes {
            let minimum = ByteCountFormatter.string(fromByteCount: minimumFreeBytes, countStyle: .file)
            return "Building maps waits for more free disk space: it needs \(minimum)."
        }
        return nil
    }
}
#endif
