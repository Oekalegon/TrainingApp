#if os(macOS)
import Charts
import SwiftUI
import TrainingCore

/// The graph under the Mac's calendar (MAC-101): daily load with fitness and fatigue beside form, over
/// the days of the grid. Dashed lines are projected from the plans.
struct FitnessGraphPanel: View {
    let graph: FitnessGraph
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 16) {
                // Also without figures, for a month to come: they are the chart's key.
                let current = graph.current(asOf: .now)
                figure(.fitness, current?.ctl)
                figure(.fatigue, current?.atl)
                figure(.form, current?.tsb)
                Spacer()
                if let note {
                    Label(note, systemImage: "arrow.up.circle.badge.clock")
                }
            }
            .font(.caption.weight(.semibold))
            .padding(.horizontal)
            HStack(spacing: 0) {
                LoadTrendChartView(graph: graph)
                FitnessChartView(
                    metrics: graph.metrics, displayedPeriodRange: graph.currentWeek, races: graph.races,
                    incompleteRange: graph.incompleteRange, days: graph.days
                )
            }
        }
        .padding(.vertical, 8)
    }

    /// Today's figure; its icon in the colour of its line is the chart's key.
    private func figure(_ kind: TrainingMetricKind, _ value: Double?) -> some View {
        Label {
            Text(value.map { "\(kind.name) \(Int($0.rounded()))" } ?? kind.name)
        } icon: {
            Image(systemName: kind.icon)
                .foregroundStyle(kind == .form ? AnyShapeStyle(.primary) : AnyShapeStyle(kind.color))
        }
    }
}

/// Each day's load as bars (planned wide and muted, performed narrow), with fitness and fatigue as lines:
/// all in the same unit.
private struct LoadTrendChartView: View {
    let graph: FitnessGraph

    var body: some View {
        let split = FitnessMetricsSplit.pastAndFuture(graph.metrics, today: .now)
        VStack(alignment: .leading, spacing: 4) {
            Text("Load, Fitness and Fatigue")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
            Chart {
                if let week = graph.currentWeek {
                    RectangleMark(xStart: .value("Week start", week.lowerBound), xEnd: .value("Week end", week.upperBound))
                        .foregroundStyle(Color.primary.opacity(0.1))
                }
                IncompleteMarks(range: graph.incompleteRange)
                // Bars sit in the middle of their day, the lines' points at the day itself.
                ForEach(graph.loads.planned, id: \.day) { point in
                    BarMark(x: .value("Day", point.day), y: .value("Planned load", point.load), width: 8, stacking: .unstacked)
                        .foregroundStyle(Color.secondary.opacity(0.45))
                }
                ForEach(graph.loads.actual, id: \.day) { point in
                    BarMark(x: .value("Day", point.day), y: .value("Performed load", point.load), width: 4, stacking: .unstacked)
                        .foregroundStyle(Color.primary)
                }
                lines(.fitness, split.past, dashed: false) { $0.ctl }
                lines(.fitness, split.future, dashed: true) { $0.ctl }
                lines(.fatigue, split.past, dashed: false) { $0.atl }
                lines(.fatigue, split.future, dashed: true) { $0.atl }
            }
            .chartXScale(domain: graph.days)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let plotFrame = proxy.plotFrame {
                        RaceChartMarkers(races: graph.races, proxy: proxy, plotArea: geometry[plotFrame])
                    }
                }
            }
            .chartLegend(.hidden)
            .frame(height: 172)
            .padding(.horizontal)
        }
    }

    /// A line per series key: Swift Charts joins marks of one series, and would lose the dashes.
    private func lines(
        _ kind: TrainingMetricKind, _ points: [FitnessMetrics], dashed: Bool, value: @escaping (FitnessMetrics) -> Double
    ) -> some ChartContent {
        ForEach(points, id: \.day) { point in
            LineMark(
                x: .value("Day", point.day), y: .value(kind.name, value(point)),
                series: .value("Series", dashed ? "\(kind.name) (projected)" : kind.name)
            )
            .foregroundStyle(kind.color)
            .lineStyle(StrokeStyle(lineWidth: 2, dash: dashed ? [5, 4] : []))
        }
    }
}
#endif
