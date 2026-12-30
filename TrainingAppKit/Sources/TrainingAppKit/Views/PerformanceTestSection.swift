import SwiftUI

/// The "Test Result" section of a done performance test (TRN-64), in a `List` or `Form`.
struct PerformanceTestSection: View {
    let summary: PerformanceTestSummary
    @Environment(\.showTestResults) private var showTestResults

    var body: some View {
        Section {
            if let failure = summary.failure {
                Label {
                    Text(failure)
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).accessibilityHidden(true)
                }
            }
            ForEach(summary.rows) { row in
                LabeledContent(row.label) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(row.value).monospacedDigit()
                        if let change = row.change {
                            Text(change).appFont(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let showTestResults {
                Button("All Results", systemImage: "chart.line.uptrend.xyaxis", action: showTestResults)
            }
        } header: {
            Text(summary.title)
        } footer: {
            if !summary.notes.isEmpty { Text(summary.notes.joined(separator: " ")) }
        }
    }
}
