import Combine
import Foundation
import Observation

/// Whether iCloud is bringing data in right now (MAC-100), for the Mac calendar's notice. The first
/// download can take many minutes, with an empty calendar until it ends.
///
/// Create it before the stores are opened: CloudKit starts importing as soon as they are, and an
/// import whose start was missed isn't shown.
@Observable
@MainActor
final class CloudDownloadStatus {
    private var running: Set<UUID> = []
    @ObservationIgnored private var subscription: AnyCancellable?

    var isDownloading: Bool { !running.isEmpty }

    init(center: NotificationCenter = .default) {
        subscription = CloudImport.progress(center: center).sink { [weak self] progress in
            // The publisher delivers on the main queue.
            MainActor.assumeIsolated { self?.record(progress) }
        }
    }

    func record(_ progress: CloudImport.Progress) {
        if progress.hasEnded {
            running.remove(progress.id)
        } else {
            running.insert(progress.id)
        }
    }
}
