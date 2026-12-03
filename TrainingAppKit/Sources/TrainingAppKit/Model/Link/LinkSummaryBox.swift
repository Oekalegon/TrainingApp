import Synchronization

/// The changes of a session so far, kept for when it breaks off.
final class LinkSummaryBox: Sendable {
    private let summary = Mutex(LinkReceiver.Summary())
    var value: LinkReceiver.Summary { summary.withLock { $0 } }
    func set(_ new: LinkReceiver.Summary) { summary.withLock { $0 = new } }
}
