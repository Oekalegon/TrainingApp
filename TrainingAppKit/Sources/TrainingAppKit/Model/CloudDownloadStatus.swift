import Combine
import Foundation
import Observation

/// Whether iCloud is bringing data in right now (MAC-100), for the Mac calendar's notice. The first
/// download can take many minutes, with an empty calendar until it ends. It also counts the imports that
/// brought changes in, for a calendar that wasn't on screen to hear of them.
///
/// Create it before the stores are opened: CloudKit starts importing as soon as they are, and an
/// import whose start was missed isn't shown, and one that ended unheard isn't counted.
@Observable
@MainActor
final class CloudDownloadStatus {
    private var running: Set<UUID> = []
    /// How many imports have brought changes in since this was made. A screen that wasn't listening yet compares it
    /// with the count it last read the stores at.
    private(set) var finishedImports = 0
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
            if progress.succeeded { finishedImports += 1 }
        } else {
            running.insert(progress.id)
        }
    }
}
