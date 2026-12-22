#if os(macOS)
import Charts
import SwiftUI
import TrainingCore

/// The graphs above the Mac's calendar (MAC-101), over its weeks and two on either side: form against its
/// zones, monotony against its own, and daily load with fitness and fatigue, each on an axis of its own.
/// The three share their days. Dashed lines are projected from the plans. The days selected in the calendar
/// and those of the issue picked in the sidebar are marked in all three, and the selected workout has a dot
/// on its day in each (MAC-111).
struct FitnessGraphPanel: View {
    /// For the marked days and the selected workout only, read here so that selecting draws the graphs anew
    /// without their caller having to.
    let viewModel: MonthCalendarViewModel
    let graph: FitnessGraph
    /// The day the figures are of, when not today.
    let figuresDate: String?
    let note: String?

    /// The height of the three charts together.
    let chartsHeight: CGFloat
    /// For a short window: form and load only, without their names.
    let isCompact: Bool

    /// What the calendar's selection and the picked issue mark on the charts.
    private struct Marked {
        let days: [MonthCalendarViewModel.DayMark]
        let workout: MonthCalendarViewModel.WorkoutDot?
    }

    @Environment(\.textScale) private var textScale

    private static let compactFormShare = 0.4
    private static let formShare = 0.34
    private static let monotonyShare = 0.24
    private static let trainingShare = 0.42
    /// Every y-axis label gets this width, on both sides of every chart, so their days line up.
    private static let axisWidth: CGFloat = 34
    private static let loadTickSteps: [Double] = [5, 10, 20, 25, 50, 100, 200, 250, 500, 1000]

    var body: some View {
        // Also without figures, for a month to come: they are the charts' key.
        let current = graph.current
        let split = FitnessMetricsSplit.pastAndFuture(graph.metrics, today: graph.today)
        // Once for the three charts.
        let marked = Marked(days: viewModel.dayMarks(in: graph.days), workout: viewModel.workoutDot(in: graph))
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 16) {
                if let figuresDate {
                    Text("On \(figuresDate):")
                }
                figure(.form, current?.tsb, color: .primary, detail: current?.tsbZone().label)
                monotonyFigure(current?.monotony)
                figure(.load, current?.load, color: .secondary)
                figure(.fitness, current?.ctl, color: TrainingMetricKind.fitness.color)
                figure(.fatigue, current?.atl, color: TrainingMetricKind.fatigue.color)
                Spacer()
                if let note {
                    Label(note, systemImage: "arrow.up.circle.badge.clock")
                }
            }
            .appFont(.caption.weight(.semibold))
            if isCompact {
                formChart(split, marked)
                    .frame(height: chartsHeight * Self.compactFormShare)
                trainingChart(split, marked)
                    .frame(height: chartsHeight * (1 - Self.compactFormShare))
            } else {
                title("Form")
                formChart(split, marked)
                    .frame(height: chartsHeight * Self.formShare)
                title("Monotony")
                monotonyChart(marked)
                    .frame(height: chartsHeight * Self.monotonyShare)
                HStack {
                    title("Daily load (TRIMP)")
                    Spacer()
                    title("Fitness and fatigue")
                }
                trainingChart(split, marked)
                    .frame(height: chartsHeight * Self.trainingShare)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .appFont(.caption2)
            .foregroundStyle(.secondary)
    }

    /// Today's figure; its icon in the colour of its marks is the chart's key.
    private func figure(_ kind: TrainingMetricKind, _ value: Double?, color: Color, detail: String? = nil) -> some View {
        Label {
            Text([kind.name, value.map { "\(Int($0.rounded()))" }, detail.map { "(\($0))" }]
                .compactMap { $0 }.joined(separator: " "))
        } icon: {
            Image(systemName: kind.icon).foregroundStyle(color)
        }
    }

    private func monotonyFigure(_ value: Double?) -> some View {
        let known = value.flatMap { $0.isFinite ? $0 : nil }
        return Label {
            Text(known.map { "Monotony \($0.formatted(.number.precision(.fractionLength(1)))) (\(MonotonyZone(monotony: $0).label))" }
                ?? "Monotony")
        } icon: {
            Image(systemName: "waveform.path").foregroundStyle(Color.red)
        }
    }

    /// Load as bars against the left axis, fitness and fatigue as lines against the right one. Swift Charts
    /// has one y-scale per chart, so the bars are drawn scaled to the lines' and the left axis says what
    /// they stand for.
    private func trainingChart(
        _ split: (past: [FitnessMetrics], future: [FitnessMetrics]), _ marked: Marked
    ) -> some View {
        let top = graph.trainingTop
        let loadTop = graph.loadTop
        let factor = top / loadTop
        let loadTicks = ActivityChartData.niceTicks(in: 0...loadTop, steps: Self.loadTickSteps, maximumCount: 4)
        return Chart {
            background(marked.days)
            // The planned bar wide and muted, the performed one narrow inside it.
            ForEach(graph.loads.planned, id: \.day) { point in
                BarMark(
                    x: .value("Day", point.day), y: .value("Planned load", point.load * factor),
                    width: 8, stacking: .unstacked
                )
                .foregroundStyle(Color.secondary.opacity(0.45))
                .accessibilityValue("\(Int(point.load.rounded()))")
            }
            ForEach(graph.loads.actual, id: \.day) { point in
                BarMark(
                    x: .value("Day", point.day), y: .value("Performed load", point.load * factor),
                    width: 4, stacking: .unstacked
                )
                .foregroundStyle(Color.primary.opacity(0.8))
                .accessibilityValue("\(Int(point.load.rounded()))")
            }
            lines(.fitness, split.past, dashed: false) { $0.ctl }
            lines(.fitness, split.future, dashed: true) { $0.ctl }
            lines(.fatigue, split.past, dashed: false) { $0.atl }
            lines(.fatigue, split.future, dashed: true) { $0.atl }
            if let selected = marked.workout {
                dot(selected.day, selected.load.map { $0 * factor }, "load")
                dot(selected.day, selected.fitness, "fitness")
                dot(selected.day, selected.fatigue, "fatigue")
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: 0...top)
        // The last chart: it writes the days all three share.
        .chartXAxis {
            AxisMarks(values: graph.weekStarts) { _ in
                AxisGridLine()
                AxisTick()
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: loadTicks.map { $0 * factor }) { value in
                AxisTick()
                AxisValueLabel {
                    axisText(value.as(Double.self).map { $0 / factor }, alignment: .trailing)
                }
            }
            AxisMarks(position: .trailing) { value in
                AxisGridLine()
                AxisValueLabel {
                    axisText(value.as(Double.self), alignment: .leading)
                }
            }
        }
        .chartPlotStyle { $0.clipped() }
        .chartLegend(.hidden)
    }

    private func formChart(
        _ split: (past: [FitnessMetrics], future: [FitnessMetrics]), _ marked: Marked
    ) -> some View {
        let domain = graph.formDomain
        return Chart {
            ForEach(TSBZoneBand.all, id: \.label) { band in
                // The outermost zones reach to the edge, however far form goes.
                RectangleMark(
                    yStart: .value("Lower", band.lowerBound == TSBZoneBand.domain.lowerBound ? domain.lowerBound : band.lowerBound),
                    yEnd: .value("Upper", band.upperBound == TSBZoneBand.domain.upperBound ? domain.upperBound : band.upperBound)
                )
                .foregroundStyle(band.color.opacity(0.12))
                .accessibilityHidden(true)
            }
            background(marked.days)
            // The primary colour: white in dark mode, and still to be seen in light mode.
            lines(.form, split.past, dashed: false, color: .primary) { $0.tsb }
            lines(.form, split.future, dashed: true, color: .primary) { $0.tsb }
            if let selected = marked.workout {
                dot(selected.day, selected.form, "form")
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: graph.weekStarts) { _ in
                AxisGridLine()
            }
        }
        .chartYAxis {
            // Nothing on the left, but as wide as the load's axis above.
            AxisMarks(position: .leading, values: [0]) { _ in
                AxisValueLabel {
                    axisText(nil, alignment: .trailing)
                }
            }
            AxisMarks(position: .trailing, values: TSBZoneBand.boundaries) { value in
                AxisGridLine()
                AxisValueLabel {
                    axisText(value.as(Double.self), alignment: .leading)
                }
            }
        }
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotFrame = proxy.plotFrame {
                    let plotArea = geometry[plotFrame]
                    RaceChartMarkers(races: graph.races, proxy: proxy, plotArea: plotArea)
                    ForEach(TSBZoneBand.all, id: \.label) { band in
                        if hasRoom(plotArea, forLabels: TSBZoneBand.all.count),
                           let y = proxy.position(forY: (band.lowerBound + band.upperBound) / 2) {
                            zoneLabel(band.label, at: y, in: plotArea)
                        }
                    }
                }
            }
        }
        .chartLegend(.hidden)
    }

    private func monotonyChart(_ marked: Marked) -> some View {
        let top = graph.monotonyTop
        let points = graph.monotonyPoints
        return Chart {
            ForEach(MonotonyZone.allCases, id: \.self) { zone in
                RectangleMark(
                    yStart: .value("Lower", zone.range(upTo: top).lowerBound),
                    yEnd: .value("Upper", zone.range(upTo: top).upperBound)
                )
                // Only the zone to stay out of is coloured.
                .foregroundStyle(zone == .monotonous ? Color.red.opacity(0.18) : .clear)
                .accessibilityHidden(true)
            }
            background(marked.days)
            ForEach(points, id: \.self) { point in
                LineMark(
                    x: .value("Day", point.day), y: .value("Monotony", point.monotony),
                    series: .value("Series", point.run)
                )
                .foregroundStyle(Color.red)
                .lineStyle(StrokeStyle(lineWidth: 2, dash: point.isProjected ? [5, 4] : []))
            }
            // A day between two without a figure would draw no line.
            ForEach(FitnessGraph.lonePoints(in: points), id: \.self) { point in
                PointMark(x: .value("Day", point.day), y: .value("Monotony", point.monotony))
                    .foregroundStyle(Color.red)
                    .symbolSize(12)
            }
            if let selected = marked.workout {
                // At the top edge when the week is beyond the axis.
                dot(selected.day, selected.monotony.map { min($0, top) }, "monotony")
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks(values: graph.weekStarts) { _ in
                AxisGridLine()
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: [0]) { _ in
                AxisValueLabel {
                    axisText(nil, alignment: .trailing)
                }
            }
            AxisMarks(position: .trailing, values: [0, MonotonyZone.evenFrom, MonotonyZone.monotonousFrom]) { value in
                AxisGridLine()
                AxisValueLabel {
                    Text(value.as(Double.self).map { $0.formatted(.number.precision(.fractionLength(0...1))) } ?? "")
                        .appFont(.caption2)
                        .frame(width: Self.axisWidth * textScale, alignment: .leading)
                }
            }
        }
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotFrame = proxy.plotFrame {
                    ForEach(MonotonyZone.allCases, id: \.self) { zone in
                        let range = zone.range(upTo: top)
                        if hasRoom(geometry[plotFrame], forLabels: MonotonyZone.allCases.count),
                           let y = proxy.position(forY: (range.lowerBound + range.upperBound) / 2) {
                            zoneLabel(zone.label, at: y, in: geometry[plotFrame])
                        }
                    }
                }
            }
        }
        .chartLegend(.hidden)
    }

    /// Whether the zones' names fit under each other: a low chart is left with its colours only.
    private func hasRoom(_ plotArea: CGRect, forLabels count: Int) -> Bool {
        plotArea.height >= CGFloat(count) * 10 * textScale
    }

    private func zoneLabel(_ label: String, at y: CGFloat, in plotArea: CGRect) -> some View {
        Text(label)
            .appFont(.caption2)
            .foregroundStyle(.secondary)
            .frame(width: 80 * textScale, alignment: .trailing)
            .position(x: plotArea.maxX - 40 * textScale - 3, y: plotArea.minY + y)
    }

    /// This week, the incomplete days and the marked ones, the same on every chart.
    @ChartContentBuilder private func background(_ marks: [MonthCalendarViewModel.DayMark]) -> some ChartContent {
        if let week = graph.currentWeek {
            RectangleMark(xStart: .value("Week start", week.lowerBound), xEnd: .value("Week end", week.upperBound))
                .foregroundStyle(Color.primary.opacity(0.1))
                .accessibilityHidden(true)
        }
        IncompleteMarks(range: graph.incompleteRange)
        ForEach(marks) { mark in
            RectangleMark(
                xStart: .value("First marked day", mark.span.lowerBound),
                xEnd: .value("Last marked day", mark.span.upperBound)
            )
            .foregroundStyle(mark.kind.color.opacity(0.22))
            .accessibilityHidden(true)
            // Edged like the issue's days in the calendar, to tell it from selected ones.
            if case .issue = mark.kind {
                ForEach([mark.span.lowerBound, mark.span.upperBound], id: \.self) { edge in
                    RuleMark(x: .value("Issue edge", edge))
                        .foregroundStyle(mark.kind.color)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                        .accessibilityHidden(true)
                }
            }
        }
    }

    /// Half a day more on either side, for the bars of the first and last day.
    private var xDomain: ClosedRange<Date> {
        graph.days.lowerBound.addingTimeInterval(-43_200)...graph.days.upperBound.addingTimeInterval(43_200)
    }

    private func axisText(_ value: Double?, alignment: Alignment) -> some View {
        Text(value.map { "\(Int($0.rounded()))" } ?? "")
            .appFont(.caption2)
            .frame(width: Self.axisWidth * textScale, alignment: alignment)
    }

    /// The selected workout's day on one series, ringed to stand out from its line or bar. Nothing without a
    /// figure for the day.
    @ChartContentBuilder private func dot(_ day: Date, _ value: Double?, _ series: String) -> some ChartContent {
        if let value {
            PointMark(x: .value("Day", day), y: .value("Selected workout's \(series)", value))
                .symbolSize(110)
                .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                .accessibilityHidden(true)
            PointMark(x: .value("Day", day), y: .value("Selected workout's \(series)", value))
                .symbolSize(50)
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel("Selected workout's \(series)")
        }
    }

    /// A line per series key: Swift Charts joins marks of one series, and would lose the dashes.
    private func lines(
        _ kind: TrainingMetricKind, _ points: [FitnessMetrics], dashed: Bool, color: Color? = nil,
        value: @escaping (FitnessMetrics) -> Double
    ) -> some ChartContent {
        ForEach(points, id: \.day) { point in
            LineMark(
                x: .value("Day", point.day), y: .value(kind.name, value(point)),
                series: .value("Series", dashed ? "\(kind.name) (projected)" : kind.name)
            )
            .foregroundStyle(color ?? kind.color)
            .lineStyle(StrokeStyle(lineWidth: 2, dash: dashed ? [5, 4] : []))
        }
    }
}

private extension MonthCalendarViewModel.DayMark.Kind {
    var color: Color {
        switch self {
        case .selection: .accentColor
        case .issue(let severity): severity.tintColor
        }
    }
}
#endif
