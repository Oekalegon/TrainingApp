#if os(macOS)
import SwiftUI

/// The Mac's side of pairing (MAC-102): the code to type on the iPhone, or that one is paired.
struct MacLinkView: View {
    let link: MacLinkViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let code = link.code {
                Text("Pair Your iPhone").appFont(.headline)
                Text("On your iPhone, open Training and go to More ▸ Integrations ▸ Mac. Type this code:")
                Text(code)
                    .appFont(.title.monospaced().weight(.semibold))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(code.filter { $0 != "-" }.map(String.init).joined(separator: " "))
            } else if link.isPaired {
                Text("iPhone Paired").appFont(.headline)
                Text("Completed workouts arrive when Training is opened on your iPhone while this app is open, on the same network.")
                if let date = link.lastUpload {
                    Text("Last upload: \(date.formatted(date: .abbreviated, time: .shortened))")
                        .foregroundStyle(.secondary)
                }
                Button("Forget iPhone") { Task { await link.unpair() } }
            }
            if let count = link.receiving {
                ReceivingView(count: count, sentMapBlocks: link.sentMapBlocks)
            }
            if let message = link.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                if link.canRetry {
                    Button("Try Again") { Task { await link.start() } }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 340, alignment: .leading)
        .padding()
    }
}

/// That an exchange with the iPhone is under way.
struct ReceivingView: View {
    let count: Int
    var sentMapBlocks = 0

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text)
        }
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        if sentMapBlocks > 0 { return "Sending maps to the iPhone… \(sentMapBlocks) so far." }
        return count == 0 ? "Receiving from the iPhone…" : "Receiving from the iPhone… \(count) workouts so far."
    }
}
#endif
