import Charts
import SwiftUI
import TrainingCore

extension ActivityRunningMetric.Kind {
    /// The colour of the metric's line and figures: one green for all the running dynamics.
    var color: Color { WorkoutColors.cadence }
}

extension ActivityRunningMetric.Rating {
    /// The metric's own green for Excellent and Good, a faded orange for Fair and a faded red for Low and High.
    func color(good: Color) -> Color {
        switch self {
        case .excellent, .good: good
        case .fair: Color.orange.opacity(0.75)
        case .low, .high: Color.red.opacity(0.75)
        }
    }
}

/// The running dynamics card of the activity screen (IOS-132): for each metric the median, the range most of the run
/// lay in (10th to 90th percentile) and how the median rates (Excellent to Low or High, at the right edge in green, orange or red), and the line over time with that range as a band and the median dashed. No
/// maximum: it would be a sensor spike. The card doesn't react to dragging; a tap on it pushes
/// ``ActivityRunningDynamicsDetailScreen`` (through `onSelect`), which has the pace and grade tables.
struct ActivityRunningDynamicsCard: View {
    let viewModel: ActivityDetailViewModel
    let metrics: [ActivityRunningMetric]
    var system: DistanceSystem = .deviceDefault
    var onSelect: () -> Void = {}

    var body: some View {
        Button(action: onSelect) { summary }
            .buttonStyle(.plain)
            .accessibilityHint("Shows each metric in large, with its median by pace and by grade")
    }

    private var summary: some View {
        // Its own height, never less: a row the list measured taller than it was drawn left a blank space above and
        // below the card (IOS-120).
        VStack(alignment: .leading, spacing: 18) {
            ForEach(metrics) { metric in
                VStack(alignment: .leading, spacing: 10) {
                    Text(metric.kind.title).appFont(.subheadline.weight(.semibold)).foregroundStyle(metric.kind.color)
                    ActivityFigureColumns(columns: 3) {
                        ActivityFigure(label: "Median", value: metric.medianText(in: system))
                        ActivityFigure(label: "10th–90th Percentile", value: metric.rangeText(in: system))
                        if let share = metric.shareOfHeight {
                            ActivityFigure(
                                label: "Of Height", value: share.formatted(.number.precision(.fractionLength(0))), unit: "%",
                                alignment: .trailing)
                        } else if let rating = metric.rating {
                            ActivityFigure(
                                label: "Rating", value: rating.rawValue, alignment: .trailing,
                                valueColor: rating.color(good: metric.kind.color))
                        }
                    }
                    ActivityRunningMetricChart(viewModel: viewModel, metric: metric, system: system)
                    if let note = metric.speedCheck?.note {
                        Text(note).appFont(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }
}

/// A running metric's chart over time: the line, its 10th to 90th percentile band and the median dashed. Small on the
/// card, large with an axis on the detail screen.
struct ActivityRunningMetricChart: View {
    let viewModel: ActivityDetailViewModel
    let metric: ActivityRunningMetric
    var system: DistanceSystem = .deviceDefault
    var height: CGFloat = 90
    var showsValueAxis = false
    /// Whether the pointer (or a finger) picks a moment, drawn as a line with the value (the detail screen); in the Mac's
    /// info panel the moment is shared, so the line shows in every chart of the tab, on the map and on the profile.
    var isSelectable = false
    @State private var selectedElapsed: Double?
    @Environment(\.workoutPanelHighlight) private var panel

    /// The moment marked: the panel's, so that all the tab's charts show it, else this chart's own.
    private var markedElapsed: Double? {
        guard isSelectable else { return nil }
        return panel.map { $0.hovered } ?? selectedElapsed
    }

    var body: some View {
        if isSelectable {
            chart
                .chartXSelection(value: $selectedElapsed)
                .reportsPanelHover(selectedElapsed)
        } else {
            // The card's chart takes no drags, which belong to the screen's scrolling.
            chart
        }
    }

    private var chart: some View {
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
            if let markedElapsed {
                RuleMark(x: .value("Time", markedElapsed))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                if let point = metric.nearestPoint(to: markedElapsed) {
                    PointMark(x: .value("Time", point.elapsed), y: .value(metric.kind.title, point.value))
                        .foregroundStyle(metric.kind.color)
                        .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit, y: .fit)) {
                            Text(metric.text(point.value, in: system))
                                .appFont(.caption.weight(.semibold)).monospacedDigit()
                                .padding(.horizontal, 4)
                                .background(.background.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
                        }
                }
            }
        }
        .chartXScale(domain: 0...max(metric.duration, 1))
        .chartYScale(domain: metric.yDomain)
        .chartXAxis { activityTimeAxis(duration: metric.duration, distance: viewModel.distanceTrack, system: system) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
        .chartYAxis { if showsValueAxis { AxisMarks(position: .leading) } }
        .activityChartSizing(height: height)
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

/// A running metric's median within each band of pace, on the detail screen (IOS-152): ground contact time, oscillation and
/// step length change with speed, so only readings at a similar pace compare. Nothing when the run had one pace.
struct ActivityPaceBandsTable: View {
    let metric: ActivityRunningMetric
    var system: DistanceSystem = .deviceDefault

    var body: some View {
        let bands = metric.paceBands(in: system)
        if !bands.isEmpty {
            ActivityTableSizing {
                Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        Text("Pace").gridColumnAlignment(.leading)
                        Text("Median")
                        Text("Time")
                        if metric.rating != nil { Text("Rating") }
                    }
                    .appFont(.caption).foregroundStyle(.secondary)
                    ForEach(bands) { band in
                        Divider()
                        GridRow {
                            Text(Self.paceRange(band, in: system)).foregroundStyle(Color.blue)
                            ActivityFigure.textWithSmallUnit(metric.text(band.median, in: system))
                                .foregroundStyle(metric.kind.color)
                            Text(WorkoutBlockCard.durationText(band.seconds)).foregroundStyle(WorkoutColors.duration)
                            if let rating = metric.rating(of: band.median) {
                                Text(rating.rawValue).foregroundStyle(rating.color(good: metric.kind.color))
                            }
                        }
                        .appFont(.subheadline).monospacedDigit()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Pace \(Self.paceRange(band, in: system))")
                        .accessibilityValue(
                            "\(metric.kind.title) \(metric.text(band.median, in: system)), "
                            + WorkoutBlockCard.durationText(band.seconds)
                            + (metric.rating(of: band.median).map { ", rated \($0.rawValue.lowercased())" } ?? ""))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "5:00–5:30 /km": the band's paces with the unit once.
    static func paceRange(_ band: ActivityRunningMetric.PaceBand, in system: DistanceSystem) -> String {
        func minutes(_ seconds: Double) -> String {
            Duration.seconds(Int(seconds.rounded())).formatted(.time(pattern: .minuteSecond))
        }
        return "\(minutes(band.fastest))–\(minutes(band.slowest)) /\(system == .metric ? "km" : "mi")"
    }
}

/// A running metric's median within each grade zone, under the pace bands on the detail screen (IOS-152): the flat is the fair comparison,
/// since a climb lengthens the contact time and shortens the step. Nothing unless two zones had a minute of running.
struct ActivityGradeBandsTable: View {
    let metric: ActivityRunningMetric
    var system: DistanceSystem = .deviceDefault

    var body: some View {
        let bands = metric.gradeBands()
        if !bands.isEmpty {
            ActivityTableSizing {
                Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        Text("Grade").gridColumnAlignment(.leading)
                        Text("Median")
                        Text("Time")
                        if metric.rating != nil { Text("Rating") }
                    }
                    .appFont(.caption).foregroundStyle(.secondary)
                    ForEach(bands) { band in
                        Divider()
                        GridRow {
                            Text("\(band.zone.name) \(band.zone.rangeText)").foregroundStyle(.primary)
                            ActivityFigure.textWithSmallUnit(metric.text(band.median, in: system))
                                .foregroundStyle(metric.kind.color)
                            Text(WorkoutBlockCard.durationText(band.seconds)).foregroundStyle(WorkoutColors.duration)
                            if let rating = metric.rating(of: band.median) {
                                Text(rating.rawValue).foregroundStyle(rating.color(good: metric.kind.color))
                            }
                        }
                        .appFont(.subheadline).monospacedDigit()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(band.zone.name), grade \(band.zone.rangeText)")
                        .accessibilityValue(
                            "\(metric.kind.title) \(metric.text(band.median, in: system)), "
                            + WorkoutBlockCard.durationText(band.seconds)
                            + (metric.rating(of: band.median).map { ", rated \($0.rawValue.lowercased())" } ?? ""))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
