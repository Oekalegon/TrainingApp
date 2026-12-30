import SwiftUI

/// One test's history (TRN-58): its graph and every result, newest first. A tap opens the result's activity.
struct TestResultSeriesView: View {
    let series: PerformanceTestSeries
    let onSelect: (PerformanceTestSeries.Entry) -> Void

    var body: some View {
        List {
            if series.entries.count > 1 {
                Section {
                    TestResultChart(series: series)
                        .frame(height: 160)
                } header: {
                    Text(series.isLowerBetter ? "\(series.valueLabel), better is higher" : series.valueLabel)
                } footer: {
                    if series.entries.contains(where: \.isSnow) {
                        Text("Filled: no snow. Hollow: in snow, compared only with other snow runs.")
                    }
                }
            }
            Section {
                ForEach(series.entries) { entry in
                    Button { onSelect(entry) } label: { row(entry) }
                        .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(series.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func row(_ entry: PerformanceTestSeries.Entry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(entry.dateText)
                    if entry.isSnow { Image(systemName: "snowflake").accessibilityLabel("in snow") }
                }
                if !entry.detail.isEmpty {
                    Text(entry.detail).appFont(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(entry.valueText).monospacedDigit()
                Text(entry.changeText).appFont(.caption).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
