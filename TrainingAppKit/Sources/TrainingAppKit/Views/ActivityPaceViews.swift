import Charts
import SwiftUI
import TrainingCore

/// The pace line with a gradient under it, for the card's small chart and the detail screen's large one (IOS-124).
/// Faster is higher: a pace is plotted negated (``ActivityPaceMeasure/plotted(_:)``).
struct ActivityPaceLineMarks: ChartContent {
    /// The readings, in seconds per kilometre: the pace line's, or the grade-adjusted pace's (IOS-133).
    let points: [ActivityChartData.Point]
    /// Where the gradient under the line ends: the bottom of the chart's axis, as plotted.
    let base: Double
    let measure: ActivityPaceMeasure
    var lineWidth: CGFloat = 1.5
    /// The line's colour: the pace chart's blue, or the grade-adjusted pace's cyan (IOS-133).
    var tint: Color = .blue

    /// The pace line of `data`.
    init(data: ActivityChartData, measure: ActivityPaceMeasure, lineWidth: CGFloat = 1.5) {
        self.init(
            points: data.pace, base: data.plottedPaceDomain(in: measure)?.lowerBound ?? 0, measure: measure, lineWidth: lineWidth)
    }

    /// A line of `points` over an axis whose bottom is `base`.
    init(
        points: [ActivityChartData.Point], base: Double, measure: ActivityPaceMeasure, lineWidth: CGFloat = 1.5,
        tint: Color = .blue
    ) {
        self.points = points
        self.base = base
        self.measure = measure
        self.lineWidth = lineWidth
        self.tint = tint
    }

    var body: some ChartContent {
        ForEach(Array(points.enumerated()), id: \.offset) { _, point in
            AreaMark(
                x: .value("Time", point.elapsed), yStart: .value("Base", base),
                yEnd: .value("Pace", plotted(point)), series: .value("Fill", point.segment)
            )
            .foregroundStyle(LinearGradient(colors: [tint.opacity(0.4), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
        }
        ForEach(Array(points.enumerated()), id: \.offset) { _, point in
            LineMark(x: .value("Time", point.elapsed), y: .value("Pace", plotted(point)), series: .value("Segment", point.segment))
                .foregroundStyle(tint)
                .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
        // A reading alone in its segment is a dot: a line needs two points.
        let counts = Dictionary(points.map { ($0.segment, 1) }, uniquingKeysWith: +)
        ForEach(points.filter { counts[$0.segment] == 1 }, id: \.elapsed) { point in
            PointMark(x: .value("Time", point.elapsed), y: .value("Pace", plotted(point)))
                .symbolSize(12)
                .foregroundStyle(tint)
        }
    }

    /// The point's figure as plotted: the reading drawn at the axis's edge keeps the edge's value.
    private func plotted(_ point: ActivityChartData.Point) -> Double {
        measure.plotted(measure.value(secondsPerKilometer: point.value))
    }
}

/// The pace card of the activity screen (IOS-123's twin, IOS-124): the pace over time with the average and a line where
/// each recorded step began. Tapping it pushes ``ActivityPaceDetailScreen`` (through `onSelect`). Like the heart rate
/// card it has no chevron and doesn't react to dragging.
struct ActivityPaceCard: View {
    let viewModel: ActivityDetailViewModel
    let measure: ActivityPaceMeasure
    /// The average pace or speed as the details grid writes it ("6:12 /km"); `nil` when the grid has none.
    let averageText: String?
    var system: DistanceSystem = .deviceDefault
    /// The best effort to mark on the chart (IOS-140), if one is selected.
    var highlight: ActivityBestEffortRow? = nil
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                if let averageText { ActivityFigureColumns { figure("Average", averageText) } }
                chart
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the \(measure.style == .pace ? "pace" : "speed") in large, its splits and histogram")
    }

    private func figure(_ label: String, _ text: String) -> some View {
        ActivityFigure(label: label, value: text, font: .title3)
    }

    private var chart: some View {
        let data = viewModel.chartData
        return Chart {
            if let highlight {
                RectangleMark(
                    xStart: .value("Start", highlight.span.lowerBound), xEnd: .value("End", highlight.span.upperBound)
                )
                .foregroundStyle(Color.blue.opacity(0.3))
                RuleMark(x: .value("Start", highlight.span.lowerBound)).foregroundStyle(Color.blue)
                RuleMark(x: .value("End", highlight.span.upperBound)).foregroundStyle(Color.blue)
            }
            ActivityStepMarks(steps: data.steps, showsBands: false)
            ActivityPaceLineMarks(data: data, measure: measure)
        }
        .chartXScale(domain: 0...max(data.duration, 1))
        .chartYScale(domain: data.plottedPaceDomain(in: measure) ?? 0...1)
        .chartXAxis { activityTimeAxis(duration: data.duration, distance: viewModel.distanceTrack) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
        .chartYAxis(.hidden)
        .activityChartSizing(height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(measure.style == .pace ? "Pace" : "Speed") over time")
        .accessibilityValue(
            measure.spokenSummary(of: data) + viewModel.spokenDistance(in: system)
                + (highlight.map { ", best \($0.id.spokenTitle) highlighted, \($0.spanText.lowercased())" } ?? ""))
    }
}

/// The splits card of the activity screen (IOS-138), a section of its own under the pace card: the fastest and the
/// slowest whole split above the splits as bars on the pace chart's axis. Tapping it pushes ``ActivityPaceDetailScreen``
/// (through `onSelect`), where the splits are listed. Without `onSelect`, as on the Mac's Splits tab, a click on a bar
/// highlights its split, as one on its table row does.
struct ActivitySplitsCard: View {
    let viewModel: ActivityDetailViewModel
    let measure: ActivityPaceMeasure
    var system: DistanceSystem = .deviceDefault
    var onSelect: (() -> Void)? = nil

    private static let spacing: CGFloat = 10
    @State private var highlightedSplit: Int?

    var body: some View {
        let rows = viewModel.splitRows(measure: measure)
        let splits = rows.map(\.split)
        // The table is outside the button: a tap on one of its rows highlights the split on the chart.
        return VStack(alignment: .leading, spacing: Self.spacing) {
            if let onSelect {
                Button(action: onSelect) {
                    charts(rows: rows, splits: splits).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the \(measure.style == .pace ? "pace" : "speed") in large, its splits and histogram")
            } else {
                charts(rows: rows, splits: splits)
            }
          ActivitySplitsTable(rows: rows, measure: measure, system: system, highlighted: $highlightedSplit)
        }
        .padding(.vertical, 4)
        .reportsPanelHighlight(rows.first { $0.id == highlightedSplit }?.span)
    }

    /// The fastest and slowest figures over the bars.
    private func charts(rows: [ActivitySplitRow], splits: [ActivitySplit]) -> some View {
        // A click picks a split only where the card leads nowhere.
        let onBar: ((Int) -> Void)? = onSelect == nil ? { highlightedSplit = highlightedSplit == $0 ? nil : $0 } : nil
        return VStack(alignment: .leading, spacing: Self.spacing) {
                let highlight = rows.first { $0.id == highlightedSplit }.flatMap { row in
                    row.span.map { (row.id, $0, "split \(row.id)") }
                }
                // Both charts grade a bar by where its figure is on the pace chart's axis, which they share (IOS-133).
                let axis = viewModel.chartData.plottedPaceDomain(in: measure)
                let adjustedBars = ActivityBar.make(gradeAdjustedSplits: rows, measure: measure, axis: axis)
                ActivityBarsTimeChart(
                    viewModel: viewModel, bars: ActivityBar.make(splits: rows, measure: measure, axis: axis), measure: measure,
                    label: "Splits",
                    spokenValue: rows.map { "\($0.id): \(measure.text($0.split.value))" }.joined(separator: ", "),
                    system: system, stackSpacing: Self.spacing, highlight: highlight, isLast: adjustedBars.isEmpty,
                    onSelectBar: onBar)
                // The grade-adjusted pace of each split on the same axis (IOS-133), for a hilly run.
                if viewModel.gradeAdjusted != nil, !adjustedBars.isEmpty {
                    Text("Grade-Adjusted \(measure.style == .pace ? "Pace" : "Speed")")
                        .appFont(.caption).foregroundStyle(.secondary)
                    ActivityBarsTimeChart(
                        viewModel: viewModel, bars: adjustedBars, measure: measure, label: "Grade-adjusted splits",
                        spokenValue: rows.compactMap { row in
                            row.gradeAdjustedValue.map { "\(row.id): \(measure.text($0))" }
                        }.joined(separator: ", "),
                        system: system, stackSpacing: Self.spacing, highlight: highlight,
                        tint: .cyan, onSelectBar: onBar)
                }
        }
    }

    private func figure(_ label: String, _ text: String) -> some View {
        ActivityFigure(label: label, value: text, font: .title3)
    }
}

/// The pace detail screen (IOS-124): the pace over time large, the splits, and the pace histogram. Dragging along the
/// line marks the same pace on the histogram, like the heart rate screen does.
struct ActivityPaceDetailScreen: View {
    let viewModel: ActivityDetailViewModel
    let averageText: String?
    let system: DistanceSystem
    private let measure: ActivityPaceMeasure
    /// The Mac's info panel (MAC-112) has the splits on a tab of their own, and the best efforts here, as the iPhone's
    /// pace card has them.
    private let showsSplits: Bool
    private let showsBestEfforts: Bool
    @State private var selectedElapsed: Double?
    /// The best effort marked on the chart (IOS-140).
    @State private var highlightedEffort: BestEffortDistance?

    init(
        viewModel: ActivityDetailViewModel, measure: ActivityPaceMeasure, averageText: String?, system: DistanceSystem,
        showsSplits: Bool = true, showsBestEfforts: Bool = false
    ) {
        self.viewModel = viewModel
        self.averageText = averageText
        self.system = system
        self.measure = measure
        self.showsSplits = showsSplits
        self.showsBestEfforts = showsBestEfforts
    }

    /// The best efforts, when they are shown.
    private var efforts: [ActivityBestEffortRow] {
        showsBestEfforts ? viewModel.bestEffortRows(sport: viewModel.activity.sport, measure: measure) : []
    }

    private var highlightedSpan: ClosedRange<Double>? {
        efforts.first { $0.id == highlightedEffort }?.span
    }

    /// The splits and the histogram, kept by the view model after the first time they are worked out.
    private var splits: [ActivitySplit] { viewModel.paceSplits(measure: measure) }
    private var data: ActivityChartData { viewModel.chartData }
    private var selectedPoint: ActivityChartData.Point? {
        selectedElapsed.flatMap { data.nearestPacePoint(to: $0) }
    }
    /// The selected reading's figure, from the value before it was drawn at the axis's edge.
    private var selectedValue: Double? {
        selectedPoint.map { measure.value(secondsPerKilometer: $0.unclamped ?? $0.value) }
    }
    private var title: String { measure.style == .pace ? "Pace" : "Speed" }

    var body: some View {
        List {
            Section {
                readout
                largeChart
            }
            if !efforts.isEmpty {
                Section("Best Efforts") {
                    ActivityBestEffortsView(rows: efforts, measure: measure, highlighted: $highlightedEffort)
                }
            }
            if let gradeAdjusted = viewModel.gradeAdjusted {
                Section("Grade-Adjusted \(title)") {
                    ActivityGradeAdjustedChart(
                        viewModel: viewModel, gradeAdjusted: gradeAdjusted, measure: measure, system: system,
                        selection: $selectedElapsed)
                }
            }
            if showsSplits, !splits.isEmpty {
                splitsSection
            }
            if let histogram = viewModel.paceHistogram(measure: measure) {
                Section("\(title) Histogram") {
                    histogramChart(histogram)
                        .listRowInsets(EdgeInsets())
                        .padding(.vertical, 8)
                }
            }
        }
        .detailScreenTitle(title)
        .reportsPanelHighlight(highlightedSpan)
        // On the screen, not a graph: either graph sets it, and one scrolled away must not take it back.
        .reportsPanelHover(selectedElapsed)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// What is under the finger, or the average and the fastest split when nothing is.
    private var readout: some View {
        HStack(alignment: .lastTextBaseline, spacing: 16) {
            if let selectedPoint, let selectedValue {
                // With a label, as the figures it replaces, so the chart under it doesn't move.
                figure(measure.style == .pace ? "Pace" : "Speed", measure.text(selectedValue))
                Spacer()
                Text(Duration.seconds(selectedPoint.elapsed).formatted(.time(pattern: .hourMinuteSecond)))
                    .appFont(.callout).monospacedDigit().foregroundStyle(.secondary)
            } else {
                ActivityFigureColumns {
                    if let averageText { figure("Average", averageText) }
                    if let best = fastestSplit { figure("Fastest Split", measure.text(best.value)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func figure(_ label: String, _ text: String) -> some View {
        ActivityFigure(label: label, value: text, font: .title2)
    }

    private var fastestSplit: ActivitySplit? { measure.fastestSplit(in: splits) }

    private var largeChart: some View {
        Chart {
            ActivityStretchMarks(span: highlightedSpan)
            ActivityStepMarks(steps: data.steps, showsBands: false)
            ActivityPaceLineMarks(data: data, measure: measure, lineWidth: 2)
            if let selectedPoint, let selectedValue {
                RuleMark(x: .value("Time", selectedPoint.elapsed))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Time", selectedPoint.elapsed), y: .value("Pace", measure.plotted(selectedValue)))
                    .foregroundStyle(.blue)
            }
        }
        .chartXScale(domain: 0...max(data.duration, 1))
        .chartYScale(domain: data.plottedPaceDomain(in: measure) ?? 0...1)
        .chartXAxis { activityTimeAxis(duration: data.duration, distance: viewModel.distanceTrack) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
        .chartYAxis { paceValueAxis(domain: data.plottedPaceDomain(in: measure) ?? 0...1, measure: measure) }
        .chartXSelection(value: $selectedElapsed)
        .activityChartSizing(height: 240)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) over time")
        .accessibilityValue(measure.spokenSummary(of: data) + viewModel.spokenDistance(in: system))
    }


    private var splitsSection: some View {
        Section {
            ActivitySplitsChart(splits: splits, measure: measure, system: system)
        } header: {
            Text("Splits (\(measure.unitText))")
        } footer: {
            Text("Worked out from the speed samples.")
        }
    }

    /// The length of a split's bar as a fraction of the best split's: longer for faster, never empty.
    static func barFraction(_ value: Double, best: Double, style: ActivityPaceMeasure.Style) -> Double {
        guard value > 0, best > 0 else { return 0.15 }
        let fraction = style == .pace ? best / value : value / best
        return min(max(fraction, 0.15), 1)
    }

    private func histogramChart(_ histogram: ActivityPaceHistogram) -> some View {
        let plottedDomain = measure.style == .pace
            ? (-histogram.domain.upperBound)...(-histogram.domain.lowerBound) : histogram.domain
        return Chart {
            if let selectedValue, histogram.domain.contains(selectedValue) {
                RuleMark(x: .value("Selected", measure.plotted(selectedValue)))
                    .foregroundStyle(Color.primary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            ForEach(histogram.bins, id: \.value) { bin in
                LineMark(x: .value("Pace", measure.plotted(bin.value + measure.binWidth / 2)), y: .value("Minutes", bin.minutes))
                    .foregroundStyle(Color.primary)
                    .lineStyle(StrokeStyle(lineWidth: 3))
                    .interpolationMethod(.monotone)
            }
        }
        .chartXScale(domain: plottedDomain)
        .chartXAxis {
            let figures = histogram.domain
            let ticks = ActivityChartData.niceTicks(in: figures, steps: measure.tickSteps, maximumCount: 6).map { measure.plotted($0) }
            AxisMarks(values: ticks) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let plotted = value.as(Double.self) { Text(measure.figureText(measure.plotted(plotted))) }
                }
            }
        }
        .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine() } }
        .frame(height: 172)
        .padding(.horizontal)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) histogram")
    }
}

/// A pace or speed axis on the leading edge: the measure's figures at round values, undoing the negation of a pace.
@MainActor
func paceValueAxis(domain: ClosedRange<Double>, measure: ActivityPaceMeasure) -> some AxisContent {
    let figures = measure.style == .pace ? (-domain.upperBound)...(-domain.lowerBound) : domain
    let ticks = ActivityChartData.niceTicks(in: figures, steps: measure.tickSteps).map { measure.plotted($0) }
    return AxisMarks(position: .leading, values: ticks) { value in
        AxisGridLine()
        AxisValueLabel {
            if let plotted = value.as(Double.self) { Text(measure.figureText(measure.plotted(plotted))) }
        }
    }
}
