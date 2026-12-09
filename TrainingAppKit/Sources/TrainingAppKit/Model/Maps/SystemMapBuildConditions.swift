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

    private struct Connection: Equatable {
        var isExpensive = false
        var isConstrained = false
    }

    /// A folder on the volume the maps are kept on.
    private let folder: URL
    private let monitor = NWPathMonitor()
    private let connection = Mutex(Connection())

    init(folder: URL) {
        self.folder = folder
    }

    /// Starts listening to the network. `onChange` is called when the connection changes, so that a pause can end.
    func start(onChange: @escaping @Sendable () -> Void) {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let new = Connection(isExpensive: path.isExpensive, isConstrained: path.isConstrained)
            let changed = connection.withLock {
                defer { $0 = new }
                return $0 != new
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
        return Self.reason(isExpensive: network.isExpensive, isConstrained: network.isConstrained, freeBytes: free)
    }

    /// - Parameter freeBytes: `nil` when it can't be read: then it doesn't hold the build back.
    static func reason(isExpensive: Bool, isConstrained: Bool, freeBytes: Int64?) -> String? {
        if isExpensive { return "Building maps waits for a connection that isn't metered." }
        if isConstrained { return "Building maps waits while Low Data Mode is on." }
        if let freeBytes, freeBytes < minimumFreeBytes {
            let minimum = ByteCountFormatter.string(fromByteCount: minimumFreeBytes, countStyle: .file)
            return "Building maps waits for more free disk space: it needs \(minimum)."
        }
        return nil
    }
}
#endif
