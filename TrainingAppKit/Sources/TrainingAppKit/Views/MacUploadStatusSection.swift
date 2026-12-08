import SwiftUI

/// What the link with the Mac is doing, as a list section; nothing when there is nothing to say.
struct MacUploadStatusSection: View {
    let status: MacUploadViewModel.Status

    var body: some View {
        if status != .idle {
            Section {
                MacUploadStatusView(status: status)
            }
        }
    }
}

/// One line, or a progress bar, for ``MacUploadViewModel/Status``.
struct MacUploadStatusView: View {
    let status: MacUploadViewModel.Status

    var body: some View {
        switch status {
        case .idle:
            EmptyView()
        case .searching:
            HStack(spacing: 8) {
                ProgressView()
                Text("Looking for the Mac…")
            }
        case .uploading(let sent, let total):
            ProgressView(value: Double(sent), total: Double(max(total, 1))) {
                Text(total == 0 ? "Uploading…" : "Uploading workout \(sent) of \(total)")
            }
        case .fetchingMaps(let received, let total):
            ProgressView(value: Double(min(received, total)), total: Double(max(total, 1))) {
                Text("Downloading maps: \(ByteCountFormatter.string(fromByteCount: received, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))")
            }
        case .upToDate(let date):
            Label("The Mac was up to date at \(date.formatted(date: .omitted, time: .shortened)).", systemImage: "checkmark.circle")
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
        }
    }
}
