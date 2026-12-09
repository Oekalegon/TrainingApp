import Charts
import SwiftUI
import TrainingCore

/// The pace line with a gradient under it, for the card's small chart and the detail screen's large one (IOS-124).
/// Faster is higher: a pace is plotted negated (``ActivityPaceMeasure/plotted(_:)``).
struct ActivityPaceLineMarks: ChartContent {
    let data: ActivityChartData
    let measure: ActivityPaceMeasure
    var lineWidth: CGFloat = 1.5

    var body: some ChartContent {
        let base = data.plottedPaceDomain(in: measure)?.lowerBound ?? 0
        ForEach(Array(data.pace.enumerated()), id: \.offset) { _, point in
            AreaMark(
                x: .value("Time", point.elapsed), yStart: .value("Base", base),
                yEnd: .value("Pace", plotted(point)), series: .value("Fill", point.segment)
            )
            .foregroundStyle(LinearGradient(colors: [Color.blue.opacity(0.4), Color.blue.opacity(0)], startPoint: .top, endPoint: .bottom))
        }
        ForEach(Array(data.pace.enumerated()), id: \.offset) { _, point in
            LineMark(x: .value("Time", point.elapsed), y: .value("Pace", plotted(point)), series: .value("Segment", point.segment))
                .foregroundStyle(.blue)
                .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
        // A reading alone in its segment is a dot: a line needs two points.
        let counts = Dictionary(data.pace.map { ($0.segment, 1) }, uniquingKeysWith: +)
        ForEach(data.pace.filter { counts[$0.segment] == 1 }, id: \.elapsed) { point in
            PointMark(x: .value("Time", point.elapsed), y: .value("Pace", plotted(point)))
                .symbolSize(12)
                .foregroundStyle(.blue)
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
    var highlightedStepID: Int?
    var system: DistanceSystem = .deviceDefault
    var onSelect: () -> Void
    /// The splits, worked out once; not shown on the card past ``maximumCardSplits`` (the detail screen has them all).
    @State private var splits: [ActivitySplit]

    /// The most splits the card shows: a long activity's many bars would make the card taller than the screen.
    static let maximumCardSplits = 25

    init(
        viewModel: ActivityDetailViewModel, measure: ActivityPaceMeasure, averageText: String?,
        highlightedStepID: Int? = nil, system: DistanceSystem = .deviceDefault, onSelect: @escaping () -> Void
    ) {
        self.viewModel = viewModel
        self.measure = measure
        self.averageText = averageText
        self.highlightedStepID = highlightedStepID
        self.system = system
        self.onSelect = onSelect
        _splits = State(initialValue: ActivitySplit.make(speed: viewModel.activity.speed, measure: measure))
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                Label(measure.style == .pace ? "Pace" : "Speed", systemImage: "speedometer")
                    .font(.headline)
                    .foregroundStyle(.blue)
                if let averageText {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(averageText).font(.title3.weight(.semibold)).monospacedDigit()
                        Text("Average").font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
                chart
                if !splits.isEmpty, splits.count <= Self.maximumCardSplits {
                    Text("Splits (\(measure.unitText))").font(.subheadline.weight(.semibold)).padding(.top, 6)
                    ActivitySplitsChart(splits: splits, measure: measure, system: system)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the \(measure.style == .pace ? "pace" : "speed") in large, its splits and histogram")
    }

    private var chart: some View {
        let data = viewModel.chartData
        return Chart {
            ActivityStepMarks(steps: data.steps, highlightedID: highlightedStepID, showsBands: false)
            ActivityPaceLineMarks(data: data, measure: measure)
        }
        .chartXScale(domain: 0...max(data.duration, 1))
        .chartYScale(domain: data.plottedPaceDomain(in: measure) ?? 0...1)
        .chartXAxis { activityTimeAxis(duration: data.duration, distance: viewModel.distanceTrack) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTrack)
        .chartYAxis(.hidden)
        .frame(height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(measure.style == .pace ? "Pace" : "Speed") over time")
        .accessibilityValue(measure.spokenSummary(of: data, highlightedStepID: highlightedStepID))
    }
}

/// What the detail screen shows besides the chart, worked out once when it opens.
struct ActivityPaceContent {
    let measure: ActivityPaceMeasure
    let splits: [ActivitySplit]
    let histogram: ActivityPaceHistogram?

    init(viewModel: ActivityDetailViewModel, measure: ActivityPaceMeasure) {
        self.measure = measure
        splits = ActivitySplit.make(speed: viewModel.activity.speed, measure: measure)
        histogram = ActivityPaceHistogram.make(chartData: viewModel.chartData, measure: measure)
    }
}

/// The pace detail screen (IOS-124): the pace over time large, the splits, and the pace histogram. Dragging along the
/// line marks the same pace on the histogram, like the heart rate screen does.
struct ActivityPaceDetailScreen: View {
    let viewModel: ActivityDetailViewModel
    let averageText: String?
    let system: DistanceSystem
    @State private var content: ActivityPaceContent
    @State private var selectedElapsed: Double?

    init(viewModel: ActivityDetailViewModel, measure: ActivityPaceMeasure, averageText: String?, system: DistanceSystem) {
        self.viewModel = viewModel
        self.averageText = averageText
        self.system = system
        _content = State(initialValue: ActivityPaceContent(viewModel: viewModel, measure: measure))
    }

    private var measure: ActivityPaceMeasure { content.measure }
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
            if !content.splits.isEmpty {
                splitsSection
            }
            if let histogram = content.histogram {
                Section("\(title) Histogram") {
                    histogramChart(histogram)
                        .listRowInsets(EdgeInsets())
                        .padding(.vertical, 8)
                }
            }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// What is under the finger, or the average and the fastest split when nothing is.
    private var readout: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            if let selectedPoint, let selectedValue {
                Text(measure.text(selectedValue)).font(.title2.weight(.semibold)).monospacedDigit()
                Spacer()
                Text(Duration.seconds(selectedPoint.elapsed).formatted(.time(pattern: .hourMinuteSecond)))
                    .font(.callout).monospacedDigit().foregroundStyle(.secondary)
            } else {
                if let averageText { figure("Average", averageText) }
                if let best = fastestSplit { figure("Best Split", measure.text(best.value)) }
                Spacer()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func figure(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text).font(.title2.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    /// The split at the best figure, over a whole unit: a short last split isn't compared.
    private var fastestSplit: ActivitySplit? {
        let whole = content.splits.filter { !$0.isPartial }
        switch measure.style {
        case .pace: return whole.min { $0.value < $1.value }
        case .speed: return whole.max { $0.value < $1.value }
        }
    }

    private var largeChart: some View {
        Chart {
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
        .activityDistanceRow(viewModel.distanceTrack)
        .chartYAxis { valueAxis(position: .leading) }
        .chartXSelection(value: $selectedElapsed)
        .frame(height: 240)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) over time")
        .accessibilityValue(measure.spokenSummary(of: data))
    }

    /// An axis of the measure's figures, undoing the negation of a pace, at round values.
    private func valueAxis(position: AxisMarkPosition) -> some AxisContent {
        let domain = data.plottedPaceDomain(in: measure) ?? 0...1
        let figures = measure.style == .pace ? (-domain.upperBound)...(-domain.lowerBound) : domain
        let ticks = ActivityChartData.niceTicks(in: figures, steps: measure.tickSteps).map { measure.plotted($0) }
        return AxisMarks(position: position, values: ticks) { value in
            AxisGridLine()
            AxisValueLabel {
                if let plotted = value.as(Double.self) { Text(measure.figureText(measure.plotted(plotted))) }
            }
        }
    }

    private var splitsSection: some View {
        Section {
            ActivitySplitsChart(splits: content.splits, measure: measure, system: system)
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
