import Charts
import SwiftUI
import TrainingCore

/// The power line with a gradient under it, for the card's small chart and the detail screen's large one (IOS-131).
/// One colour: there are no power zones yet.
struct ActivityPowerLineMarks: ChartContent {
    let power: ActivityPower
    var lineWidth: CGFloat = 1.5

    var body: some ChartContent {
        ForEach(Array(power.points.enumerated()), id: \.offset) { _, point in
            AreaMark(
                x: .value("Time", point.elapsed), yStart: .value("Base", power.yDomain.lowerBound),
                yEnd: .value("Power", point.watts), series: .value("Fill", point.segment)
            )
            .foregroundStyle(LinearGradient(
                colors: [WorkoutColors.power.opacity(0.4), WorkoutColors.power.opacity(0)], startPoint: .top, endPoint: .bottom))
        }
        ForEach(Array(power.points.enumerated()), id: \.offset) { _, point in
            LineMark(x: .value("Time", point.elapsed), y: .value("Power", point.watts), series: .value("Segment", point.segment))
                .foregroundStyle(WorkoutColors.power)
                .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
        // A reading alone in its segment is a dot: a line needs two points.
        let counts = Dictionary(power.points.map { ($0.segment, 1) }, uniquingKeysWith: +)
        ForEach(power.points.filter { counts[$0.segment] == 1 }, id: \.elapsed) { point in
            PointMark(x: .value("Time", point.elapsed), y: .value("Power", point.watts))
                .symbolSize(12)
                .foregroundStyle(WorkoutColors.power)
        }
    }
}

/// The average, maximum and normalized power, as the card and the detail screen show them.
struct ActivityPowerFigures: View {
    let power: ActivityPower
    var font: Font = .title3

    var body: some View {
        figure("Average", power.stats.averageWatts)
        figure("Maximum", power.stats.maximumWatts)
        if let normalized = power.stats.normalizedWatts {
            figure("Normalized", normalized)
        }
    }

    private func figure(_ label: String, _ watts: Double) -> some View {
        ActivityFigure(label: label, value: ActivityPower.wattsNumber(watts), unit: "W", font: font)
    }
}

/// How long was spent at each power: a continuous line like the pace histogram, without zones (IOS-131).
struct ActivityPowerHistogramChart: View {
    let power: ActivityPower
    /// The power under the finger on the line chart, marked with a dashed line; `nil` when nothing is.
    var markerWatts: Double? = nil
    var height: CGFloat = 130

    var body: some View {
        Chart {
            if let markerWatts, power.histogramDomain.contains(markerWatts) {
                RuleMark(x: .value("Selected", markerWatts))
                    .foregroundStyle(Color.primary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            ForEach(power.bins, id: \.watts) { bin in
                AreaMark(x: .value("Power", bin.watts + power.binWatts / 2), y: .value("Minutes", bin.minutes))
                    .foregroundStyle(LinearGradient(
                        colors: [WorkoutColors.power.opacity(0.35), WorkoutColors.power.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Power", bin.watts + power.binWatts / 2), y: .value("Minutes", bin.minutes))
                    .foregroundStyle(WorkoutColors.power)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.monotone)
            }
        }
        .chartXScale(domain: power.histogramDomain)
        .chartXAxis {
            let ticks = ActivityChartData.niceTicks(in: power.histogramDomain, steps: [25, 50, 100, 200], maximumCount: 6)
            AxisMarks(values: ticks) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let watts = value.as(Double.self) { Text(ActivityPower.wattsText(watts)) }
                }
            }
        }
        .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine() } }
        .frame(height: height)
        .dynamicTypeSize(...ActivityTextSize.largest)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power histogram")
    }
}

/// The power card of the activity screen (IOS-131), built like the heart rate card: the average, maximum (held 10 s)
/// and normalized power, the line over time with a line where each recorded step began, and the histogram under it.
/// Tapping it pushes ``ActivityPowerDetailScreen`` (through `onSelect`); it doesn't react to dragging.
struct ActivityPowerCard: View {
    let viewModel: ActivityDetailViewModel
    let power: ActivityPower
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                ActivityFigureColumns(columns: 3) { ActivityPowerFigures(power: power) }
                chart
                ActivityPowerHistogramChart(power: power)
                    .padding(.top, 6)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the power in large and its histogram")
    }

    private var chart: some View {
        Chart {
            ActivityStepMarks(steps: viewModel.chartData.steps, showsBands: false)
            ActivityPowerLineMarks(power: power)
        }
        .chartXScale(domain: 0...max(power.duration, 1))
        .chartYScale(domain: power.yDomain)
        .chartXAxis { activityTimeAxis(duration: power.duration, distance: viewModel.distanceTrack) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: .deviceDefault))
        .chartYAxis(.hidden)
        .activityChartSizing(height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power over time")
        .accessibilityValue(power.spokenSummary + viewModel.spokenDistance())
    }
}

/// The power detail screen (IOS-131): the line large and the histogram. Dragging along the line shows the same power
/// on the histogram, one moment shared by the screen's charts (`docs/design/activity-sheet.md`, "Moving through the
/// charts"). The Mac shows it as the info panel's Power tab.
struct ActivityPowerDetailScreen: View {
    let viewModel: ActivityDetailViewModel
    /// The moment the athlete is dragging across, in seconds since the start; `nil` when they aren't.
    @State private var selectedElapsed: Double?

    private var power: ActivityPower? { viewModel.power }
    private var selectedPoint: ActivityPower.Point? {
        selectedElapsed.flatMap { power?.nearestPoint(to: $0) }
    }

    var body: some View {
        List {
            if let power {
                Section {
                    readout(power)
                    largeChart(power)
                }
                Section("Power Histogram") {
                    ActivityPowerHistogramChart(power: power, markerWatts: selectedPoint?.watts, height: 172)
                        .padding(.vertical, 8)
                }
            }
        }
        .detailScreenTitle("Power")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// What is under the finger, or the figures when nothing is.
    @ViewBuilder
    private func readout(_ power: ActivityPower) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 16) {
            if let point = selectedPoint {
                ActivityFigure(label: "Power", value: ActivityPower.wattsNumber(point.watts), unit: "W", font: .title2)
                Spacer()
                Text(Duration.seconds(point.elapsed).formatted(.time(pattern: .hourMinuteSecond)))
                    .font(.callout).monospacedDigit().foregroundStyle(.secondary)
            } else {
                ActivityFigureColumns(columns: 3) { ActivityPowerFigures(power: power, font: .title2) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func largeChart(_ power: ActivityPower) -> some View {
        Chart {
            ActivityStepMarks(steps: viewModel.chartData.steps, showsBands: false)
            ActivityPowerLineMarks(power: power, lineWidth: 2)
            if let selectedPoint {
                RuleMark(x: .value("Time", selectedPoint.elapsed))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Time", selectedPoint.elapsed), y: .value("Power", selectedPoint.watts))
                    .foregroundStyle(WorkoutColors.power)
            }
        }
        .chartXScale(domain: 0...max(power.duration, 1))
        .chartYScale(domain: power.yDomain)
        .chartXAxis { activityTimeAxis(duration: power.duration, distance: viewModel.distanceTrack) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: .deviceDefault))
        .chartYAxis { AxisMarks(position: .leading) }
        .chartXSelection(value: $selectedElapsed)
        .reportsPanelHover(selectedElapsed)
        .activityChartSizing(height: 240)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power over time")
        .accessibilityValue(power.spokenSummary + viewModel.spokenDistance())
    }
}
