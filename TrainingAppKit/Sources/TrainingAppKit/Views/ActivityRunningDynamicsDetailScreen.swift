import Charts
import SwiftUI
import TrainingCore

/// The running dynamics detail screen (IOS-132): for each metric the figures and the chart large, and its median within
/// each band of pace and each grade zone, which the card leaves out.
struct ActivityRunningDynamicsDetailScreen: View {
    let viewModel: ActivityDetailViewModel
    let metrics: [ActivityRunningMetric]
    var system: DistanceSystem = .deviceDefault

    var body: some View {
        List {
            ForEach(metrics) { metric in
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        ActivityFigureColumns(columns: 3) {
                            ActivityFigure(label: "Median", value: metric.medianText(in: system), font: .title2)
                            ActivityFigure(label: "10th–90th Percentile", value: metric.rangeText(in: system), font: .title2)
                            if let share = metric.shareOfHeight {
                                ActivityFigure(
                                    label: "Of Height", value: share.formatted(.number.precision(.fractionLength(0))),
                                    unit: "%", font: .title2, alignment: .trailing)
                            } else if let rating = metric.rating {
                                ActivityFigure(
                                    label: "Rating", value: rating.rawValue, font: .title2, alignment: .trailing,
                                    valueColor: rating.color(good: metric.kind.color))
                            }
                        }
                        ActivityRunningMetricChart(
                            viewModel: viewModel, metric: metric, system: system, height: 190, showsValueAxis: true,
                            isSelectable: true)
                        if let note = metric.speedCheck?.note {
                            Text(note).appFont(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
                    ActivityPaceBandsTable(metric: metric, system: system)
                    ActivityGradeBandsTable(metric: metric, system: system)
                } header: {
                    Text(metric.kind.title).foregroundStyle(metric.kind.color)
                }
            }
        }
        .detailScreenTitle(metrics.allSatisfy { $0.kind == .pedalCadence } ? "Cadence" : "Running Dynamics")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
