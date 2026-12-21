import Charts
import SwiftUI
import TrainingCore

/// "Other Times" in the planned workout card of a done activity (IOS-134): the graphs of the template's earlier runs, or the
/// line saying why there are none, with what the graphs are made of under them.
struct TemplateProgressSection: View {
    let result: TemplateProgressResult

    var body: some View {
        if let charts = result.charts {
            VStack(alignment: .leading, spacing: 6) {
                Text("Other Times").font(.headline).accessibilityAddTraits(.isHeader)
                TemplateProgressChartsCard(charts: charts)
                Text(charts.basis).font(.caption).foregroundStyle(.secondary)
            }
        } else if let hint = result.hint {
            VStack(alignment: .leading, spacing: 4) {
                Text("Other Times").font(.headline).accessibilityAddTraits(.isHeader)
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// The grade-adjusted pace and the average power of each time the athlete did this activity's template with similar settings,
/// a point on the day it was done with a line through them (IOS-134). The run being shown has a larger point inside a
/// gradient halo. Faster is higher on the pace graph, as on the other pace graphs.
struct TemplateProgressChartsCard: View {
    let charts: TemplateProgressCharts

    var body: some View {
        if let measure = charts.measure, !charts.pace.isEmpty, let summary = charts.paceSummary {
            let plotted = charts.plottedPace
            graph(
                title: charts.paceTitle, points: plotted, color: .blue, summary: summary,
                domain: PowerProgressViewModel.domain(plotted.map { PowerProgressViewModel.Point(date: $0.date, value: $0.value) }),
                axis: { Text(measure.figureText(-$0)) })
        }
        if !charts.power.isEmpty, let summary = charts.powerSummary {
            graph(
                title: charts.powerTitle, points: charts.power, color: WorkoutColors.power, summary: summary,
                domain: PowerProgressViewModel.domain(charts.power.map { PowerProgressViewModel.Point(date: $0.date, value: $0.value) }),
                axis: { Text("\(Int($0.rounded()))") })
        }
    }

    private func graph<Axis: View>(
        title: String, points: [TemplateProgressCharts.Point], color: Color, summary: String,
        domain: ClosedRange<Double>, @ViewBuilder axis: @escaping (Double) -> Axis
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            Chart {
                // The halo first, so the line and the points lie over it.
                ForEach(points.filter(\.isThisRun)) { point in
                    PointMark(x: .value("Date", point.date), y: .value(title, point.value))
                        .foregroundStyle(.clear)
                        .symbol { Self.halo(color) }
                }
                ForEach(points) { point in
                    LineMark(x: .value("Date", point.date), y: .value(title, point.value))
                        .foregroundStyle(color.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                }
                ForEach(points) { point in
                    PointMark(x: .value("Date", point.date), y: .value(title, point.value))
                        .foregroundStyle(color)
                        .symbolSize(point.isThisRun ? 90 : 36)
                }
            }
            .chartYScale(domain: domain)
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel { if let number = value.as(Double.self) { axis(number) } }
                }
            }
            .frame(height: 140)
            .accessibilityElement()
            .accessibilityLabel(summary)
        }
        .padding(.vertical, 6)
    }

    /// The glow round this run's point: the colour at its centre fading to nothing at the edge.
    private static func halo(_ color: Color) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(0.6), color.opacity(0)], center: .center, startRadius: 0, endRadius: 18))
            .frame(width: 36, height: 36)
    }
}
