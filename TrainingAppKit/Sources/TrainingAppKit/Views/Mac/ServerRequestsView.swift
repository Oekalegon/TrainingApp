#if os(macOS)
import SwiftUI
import TrainingToolsMCP

/// The requests clients have made of the server, newest first, with what was sent for each (KIT-23). No results are kept.
struct ServerRequestsView: View {
    let server: TrainingServer

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appearsActive) private var appearsActive
    /// `nil` until the log has been read, so an unread log isn't shown as an empty one.
    @State private var calls: [ToolCall]?

    var body: some View {
        VStack(spacing: 0) {
            if let calls, calls.isEmpty {
                ContentUnavailableView("No Requests Yet", systemImage: "tray")
                    .frame(maxHeight: .infinity)
            } else {
                List(Array((calls ?? []).enumerated()), id: \.offset) { _, call in
                    row(call)
                }
            }
            Divider()
            HStack {
                Button("Clear", role: .destructive) {
                    Task {
                        await server.clearCalls()
                        calls = await server.recentCalls()
                    }
                }
                .disabled(calls?.isEmpty ?? true)
                Spacer()
                Button("Refresh") {
                    Task { calls = await server.recentCalls() }
                }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 520, height: 420)
        .task { calls = await server.recentCalls() }
        // Coming back from the client, what it just asked for is there.
        .onChange(of: appearsActive) { _, isActive in
            if isActive {
                Task { calls = await server.recentCalls() }
            }
        }
    }

    private func row(_ call: ToolCall) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(call.tool).monospaced()
                Spacer()
                Text(call.date, format: .dateTime.day().month().hour().minute().second())
                    .foregroundStyle(.secondary)
            }
            if !call.argumentSummary.isEmpty {
                Text(call.argumentSummary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(call.outcomeSummary)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }
}
#endif
