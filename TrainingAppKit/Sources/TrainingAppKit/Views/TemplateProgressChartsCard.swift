import Charts
import SwiftUI
import TrainingCore

/// "Matched Workouts" in the planned workout card of a done activity (IOS-134): the graph of the template's earlier runs, or
/// the line saying why there is none, under one line saying what a match is.
struct TemplateProgressSection: View {
    let result: TemplateProgressResult

    var body: some View {
        if let charts = result.charts {
            VStack(alignment: .leading, spacing: 4) {
                header
                TemplateProgressChartsCard(charts: charts)
            }
            .padding(.top, 16)
        } else if let hint = result.hint {
            VStack(alignment: .leading, spacing: 4) {
                header
                Text(hint).appFont(.caption).foregroundStyle(.secondary)
            }
            .padding(.top, 16)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Matched Workouts").appFont(.headline).accessibilityAddTraits(.isHeader)
            Text("Same type of workout and settings, whatever the route.")
                .appFont(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

/// The grade-adjusted pace of each time the athlete did this activity's template with similar settings (IOS-134): a point on
/// the day it was done, and a moving average through them. The activity being shown has a larger point inside a gradient
/// halo. Faster is higher, as on the other pace graphs; there is no value axis, the labels say it.
struct TemplateProgressChartsCard: View {
    let charts: TemplateProgressCharts
    private let color = Color.cyan  // the grade-adjusted pace colour, as on the activity graph

    var body: some View {
        // Worked out once per render, not for every mark.
        let curve = charts.curve
        let labeled = charts.labeledIDs
        VStack(alignment: .leading, spacing: 4) {
            Text(charts.title).appFont(.caption).foregroundStyle(.secondary)
            Chart {
                // The halo first, so the curve and the points lie over it.
                ForEach(charts.pace.filter(\.isThisRun)) { point in
                    PointMark(x: .value("Date", point.date), y: .value("Pace", point.value))
                        .foregroundStyle(.clear)
                        .symbol { halo }
                }
                ForEach(curve) { sample in
                    LineMark(x: .value("Date", sample.date), y: .value("Pace", sample.value))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(color.opacity(0.45))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
                ForEach(charts.pace) { point in
                    PointMark(x: .value("Date", point.date), y: .value("Pace", point.value))
                        .foregroundStyle(color)
                        .symbolSize(point.isThisRun ? 70 : 28)
                }
                // Only the slowest, the fastest and this run have their pace written beside them.
                ForEach(charts.pace.filter { labeled.contains($0.id) }) { point in
                    PointMark(x: .value("Date", point.date), y: .value("Pace", point.value))
                        .foregroundStyle(.clear)
                        .annotation(
                            position: charts.labelIsLeading(point) ? .leading : .trailing, spacing: 4,
                            overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
                        ) {
                            Text(charts.label(for: point))
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(point.isThisRun ? .primary : .secondary)
                        }
                }
            }
            // The curve can run past the points, so the range holds both.
            .chartYScale(domain: PowerProgressViewModel.domain(
                charts.pace.map { PowerProgressViewModel.Point(date: $0.date, value: $0.value) }
                    + curve.map { PowerProgressViewModel.Point(date: $0.date, value: $0.value) }))
            .chartYAxis(.hidden)
            // Dates along the bottom; the height leaves the plot about 70 pt over the axis labels.
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Color.gray.opacity(0.25))
                    AxisTick().foregroundStyle(Color.gray.opacity(0.6))
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        .foregroundStyle(Color.gray)
                }
            }
            // A custom set of axis marks draws no axis line, so the plot area gets its own baseline.
            .chartPlotStyle { plot in
                plot.overlay(alignment: .bottom) { Rectangle().fill(Color.gray.opacity(0.6)).frame(height: 1) }
            }
            .frame(height: 96)
            .accessibilityElement()
            .accessibilityLabel(charts.summary)
        }
    }

    /// The glow round this run's point: the colour at its centre fading to nothing at the edge.
    private var halo: some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(0.6), color.opacity(0)], center: .center, startRadius: 0, endRadius: 14))
            .frame(width: 28, height: 28)
    }
}
