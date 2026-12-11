import Charts
import SwiftUI
import TrainingCore

extension ActivityRunningMetric.Kind {
    /// The colour of the metric's line and figures.
    var color: Color {
        switch self {
        case .cadence: WorkoutColors.cadence
        case .groundContactTime: WorkoutColors.groundContact
        case .verticalOscillation: WorkoutColors.verticalOscillation
        case .stepLength: WorkoutColors.stepLength
        case .verticalRatio: WorkoutColors.verticalRatio
        }
    }
}

/// The running dynamics card of the activity screen (IOS-132): for each metric the median, the range most of the run
/// lay in (10th to 90th percentile) and how the median rates (Excellent to Low or High), and the line over time with that range as a band and the median dashed. No
/// maximum: it would be a sensor spike. The card doesn't react to dragging and has no detail screen yet.
struct ActivityRunningDynamicsCard: View {
    let viewModel: ActivityDetailViewModel
    let metrics: [ActivityRunningMetric]
    var system: DistanceSystem = .deviceDefault

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(metrics) { metric in
                VStack(alignment: .leading, spacing: 10) {
                    Text(metric.kind.title).font(.subheadline.weight(.semibold)).foregroundStyle(metric.kind.color)
                    ActivityFigureColumns(columns: 3) {
                        ActivityFigure(label: "Median", value: metric.medianText(in: system))
                        ActivityFigure(label: "10th–90th Percentile", value: metric.rangeText(in: system))
                        if let rating = metric.rating {
                            ActivityFigure(label: "Rating", value: rating.rawValue)
                        }
                    }
                    chart(metric)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func chart(_ metric: ActivityRunningMetric) -> some View {
        Chart {
            ActivityStepMarks(steps: viewModel.chartData.steps, showsBands: false)
            RectangleMark(
                xStart: .value("Start", 0), xEnd: .value("End", max(metric.duration, 1)),
                yStart: .value("10th percentile", metric.low), yEnd: .value("90th percentile", metric.high)
            )
            .foregroundStyle(metric.kind.color.opacity(0.12))
            ActivityRunningMetricLineMarks(metric: metric)
            RuleMark(y: .value("Median", metric.median))
                .foregroundStyle(metric.kind.color.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .chartXScale(domain: 0...max(metric.duration, 1))
        .chartYScale(domain: metric.yDomain)
        .chartXAxis { activityTimeAxis(duration: metric.duration, distance: viewModel.distanceTrack, system: system) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
        .chartYAxis(.hidden)
        .activityChartSizing(height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(metric.kind.title) over time")
        .accessibilityValue(metric.spokenSummary(in: system) + viewModel.spokenDistance(in: system))
    }
}

/// A running metric's line with a gradient under it, in the metric's colour.
struct ActivityRunningMetricLineMarks: ChartContent {
    let metric: ActivityRunningMetric
    var lineWidth: CGFloat = 1.5

    var body: some ChartContent {
        let color = metric.kind.color
        let base = metric.yDomain.lowerBound
        ForEach(Array(metric.points.enumerated()), id: \.offset) { _, point in
            AreaMark(
                x: .value("Time", point.elapsed), yStart: .value("Base", base),
                yEnd: .value(metric.kind.title, point.value), series: .value("Fill", point.segment)
            )
            .foregroundStyle(LinearGradient(
                colors: [color.opacity(0.45), color.opacity(0)], startPoint: .top, endPoint: .bottom))
        }
        ForEach(Array(metric.points.enumerated()), id: \.offset) { _, point in
            LineMark(
                x: .value("Time", point.elapsed), y: .value(metric.kind.title, point.value),
                series: .value("Segment", point.segment)
            )
            .foregroundStyle(color)
            .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
        // A reading alone in its segment is a dot: a line needs two points.
        let counts = Dictionary(metric.points.map { ($0.segment, 1) }, uniquingKeysWith: +)
        ForEach(metric.points.filter { counts[$0.segment] == 1 }, id: \.elapsed) { point in
            PointMark(x: .value("Time", point.elapsed), y: .value(metric.kind.title, point.value))
                .symbolSize(12)
                .foregroundStyle(color)
        }
    }
}
