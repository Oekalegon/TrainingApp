import Charts
import SwiftUI
import TrainingCore

/// The running dynamics card of the activity screen (IOS-132): for now the mean and highest cadence and the cadence
/// over time. The vertical oscillation, ground contact time and stride length join it with IOS-129. Like the other
/// cards it doesn't react to dragging.
struct ActivityCadenceCard: View {
    let viewModel: ActivityDetailViewModel
    let cadence: ActivityCadence
    var system: DistanceSystem = .deviceDefault

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ActivityFigureColumns(columns: 3) {
                ActivityFigure(label: "Mean Cadence", value: "\(Int(cadence.mean.rounded()))", unit: "spm")
                ActivityFigure(label: "Max Cadence", value: "\(Int(cadence.maximum.rounded()))", unit: "spm")
            }
            chart
        }
        .padding(.vertical, 4)
    }

    private var chart: some View {
        Chart {
            ActivityStepMarks(steps: viewModel.chartData.steps, showsBands: false)
            ActivityCadenceLineMarks(cadence: cadence)
            RuleMark(y: .value("Mean", cadence.mean))
                .foregroundStyle(WorkoutColors.cadence.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .chartXScale(domain: 0...max(cadence.duration, 1))
        .chartYScale(domain: cadence.yDomain)
        .chartXAxis { activityTimeAxis(duration: cadence.duration, distance: viewModel.distanceTrack, system: system) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
        .chartYAxis { AxisMarks(position: .leading) }
        .activityChartSizing(height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cadence over time")
        .accessibilityValue(cadence.spokenSummary + viewModel.spokenDistance(in: system))
    }
}

/// The cadence line with a gradient under it, in the cadence colour.
struct ActivityCadenceLineMarks: ChartContent {
    let cadence: ActivityCadence
    var lineWidth: CGFloat = 1.5

    var body: some ChartContent {
        let base = cadence.yDomain.lowerBound
        ForEach(Array(cadence.points.enumerated()), id: \.offset) { _, point in
            AreaMark(
                x: .value("Time", point.elapsed), yStart: .value("Base", base),
                yEnd: .value("Cadence", point.perMinute), series: .value("Fill", point.segment)
            )
            .foregroundStyle(LinearGradient(
                colors: [WorkoutColors.cadence.opacity(0.45), WorkoutColors.cadence.opacity(0)],
                startPoint: .top, endPoint: .bottom))
        }
        ForEach(Array(cadence.points.enumerated()), id: \.offset) { _, point in
            LineMark(
                x: .value("Time", point.elapsed), y: .value("Cadence", point.perMinute),
                series: .value("Segment", point.segment)
            )
            .foregroundStyle(WorkoutColors.cadence)
            .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
        // A reading alone in its segment is a dot: a line needs two points.
        let counts = Dictionary(cadence.points.map { ($0.segment, 1) }, uniquingKeysWith: +)
        ForEach(cadence.points.filter { counts[$0.segment] == 1 }, id: \.elapsed) { point in
            PointMark(x: .value("Time", point.elapsed), y: .value("Cadence", point.perMinute))
                .symbolSize(12)
                .foregroundStyle(WorkoutColors.cadence)
        }
    }
}
