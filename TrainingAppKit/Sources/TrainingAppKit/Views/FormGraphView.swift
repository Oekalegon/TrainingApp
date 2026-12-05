import Charts
import SwiftUI
import TrainingCore

/// The form graph of the iPhone's form card (IOS-103, see `docs/design/ios-redesign.md`): the fitness line in the
/// colour of the zone the athlete is in, over zone bands that follow fatigue.
///
/// After today the line is muted and the bands fainter. Today has a rule and a dot, and the micro-cycle shown can be
/// marked. It draws what ``FormGraph`` holds and loads nothing; the card around it names the zone, since the colour
/// mustn't be the only sign.
struct FormGraphView: View {
    let graph: FormGraph
    /// The first to the last day of the micro-cycle to mark; `nil` marks none.
    var shownPeriod: ClosedRange<Date>? = nil

    static let plotHeight: CGFloat = 170

    private static let pastBandOpacity = 0.24
    private static let futureBandOpacity = 0.1
    private static let lineWidth: CGFloat = 3.5
    private static let fatigueStyle = StrokeStyle(lineWidth: 1, dash: [2, 3])
    private static let dotSize: CGFloat = 12

    @ScaledMetric(relativeTo: .caption2) private var labelHeight: CGFloat = 16

    var body: some View {
        VStack(spacing: 4) {
            chart
                .frame(height: Self.plotHeight)
                .overlay {
                    // Only once the days are known to be loaded: until then there may well be figures.
                    if graph.days.isEmpty && graph.coversWindow {
                        Text("No Form Data")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            dateLabels
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fitness graph, coloured by form zone")
        .accessibilityValue(graph.spokenSummary())
    }

    private var chart: some View {
        let domain = graph.fitnessDomain
        return Chart {
            bands(of: graph.past, name: "past", opacity: Self.pastBandOpacity, domain: domain)
            bands(of: graph.future, name: "future", opacity: Self.futureBandOpacity, domain: domain)
            fatigueLine
            fitnessLine
        }
        .chartXScale(domain: graph.window)
        .chartYScale(domain: domain)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        // The bands reach beyond the vertical range, which fits the fitness line alone.
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotFrame = proxy.plotFrame {
                    marks(proxy: proxy, plotArea: geometry[plotFrame])
                }
            }
        }
    }

    // Each kind of mark has a builder of its own: in one expression the compiler can't type-check them in time.
    @ChartContentBuilder
    private func bands(of days: [FormGraphDay], name: String, opacity: Double, domain: ClosedRange<Double>)
        -> some ChartContent
    {
        ForEach(Array(FormGraph.runs(of: days).enumerated()), id: \.offset) { index, run in
            ForEach(TSBZone.allCases, id: \.self) { zone in
                ForEach(run) { day in
                    let band = graph.band(for: zone, on: day, in: domain)
                    AreaMark(
                        x: .value("Day", day.day),
                        yStart: .value("From", band.lowerBound),
                        yEnd: .value("To", band.upperBound),
                        series: .value("Band", "\(name) \(index) \(zone.label)")
                    )
                    .foregroundStyle(zone.color.opacity(opacity))
                }
            }
        }
    }

    @ChartContentBuilder
    private var fatigueLine: some ChartContent {
        ForEach(Array(FormGraph.runs(of: graph.days).enumerated()), id: \.offset) { index, run in
            ForEach(run) { day in
                LineMark(
                    x: .value("Day", day.day),
                    y: .value("Fatigue", day.fatigue),
                    series: .value("Line", "fatigue \(index)")
                )
                .foregroundStyle(Color.primary.opacity(0.25))
                .lineStyle(Self.fatigueStyle)
            }
        }
    }

    @ChartContentBuilder
    private var fitnessLine: some ChartContent {
        ForEach(graph.lineParts) { part in
            ForEach(part.points, id: \.date) { point in
                LineMark(
                    x: .value("Day", point.date),
                    y: .value("Fitness", point.fitness),
                    series: .value("Line", "fitness \(part.id)")
                )
                .foregroundStyle(Self.lineColor(part.zone, isFuture: part.isFuture))
                .lineStyle(StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round, lineJoin: .round))
            }
        }
        ForEach(graph.loneDays) { day in
            PointMark(x: .value("Day", day.day), y: .value("Fitness", day.fitness))
                .foregroundStyle(Self.lineColor(day.zone, isFuture: day.day > graph.today))
                .symbolSize(20)
        }
    }

    /// The line's colour in `zone`; less saturated for what is still to come.
    static func lineColor(_ zone: TSBZone, isFuture: Bool) -> Color {
        isFuture ? zone.color.mix(with: .gray, by: 0.55).opacity(0.85) : zone.color
    }

    /// The marked micro-cycle and today's rule and dot, drawn over the plot, where the dot isn't clipped.
    @ViewBuilder
    private func marks(proxy: ChartProxy, plotArea: CGRect) -> some View {
        if let shownPeriod, let highlight = graph.highlight(of: shownPeriod),
           let start = proxy.position(forX: highlight.lowerBound), let end = proxy.position(forX: highlight.upperBound) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.primary.opacity(0.05))
                .strokeBorder(Color.primary.opacity(0.22))
                .frame(width: end - start, height: plotArea.height)
                .position(x: plotArea.minX + (start + end) / 2, y: plotArea.midY)
        }
        if graph.position(of: graph.today) != nil, let x = proxy.position(forX: graph.today) {
            Rectangle()
                .fill(Color.primary.opacity(0.5))
                .frame(width: 1, height: plotArea.height)
                .position(x: plotArea.minX + x, y: plotArea.midY)
            if let figures = graph.todayFigures, let y = proxy.position(forY: figures.fitness) {
                Circle()
                    .fill(figures.zone.color)
                    .strokeBorder(Color.primary, lineWidth: 2)
                    .frame(width: Self.dotSize, height: Self.dotSize)
                    .position(x: plotArea.minX + x, y: plotArea.minY + y)
            }
        }
    }

    /// The first and last day below the graph's ends, and "Today" below its rule. An end gives way when today is
    /// close to it.
    private var dateLabels: some View {
        let today = graph.position(of: graph.today)
        return GeometryReader { geometry in
            ZStack {
                if today.map({ $0 > 0.22 }) ?? true {
                    Text(graph.axisText(graph.window.lowerBound))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if today.map({ $0 < 0.78 }) ?? true {
                    Text(graph.axisText(graph.window.upperBound))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                if let today {
                    Text("Today")
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                        .fixedSize()
                        .position(
                            x: min(max(today * geometry.size.width, 20), geometry.size.width - 20),
                            y: geometry.size.height / 2
                        )
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(height: labelHeight)
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}

#Preview {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let today = calendar.startOfDay(for: .now)
    let loads = (-120...21).map { offset in
        DayLoad(
            day: calendar.date(byAdding: .day, value: offset, to: today)!,
            load: offset % 7 == 0 ? 0 : Double(40 + abs(offset * 37 % 90)), isProjected: offset >= 0
        )
    }
    let graph = FormGraph.make(
        metrics: FitnessMetricsCalculator().metrics(for: loads, parameters: LoadModelParameters(), seed: nil),
        window: FormGraph.window(around: today, calendar: calendar), asOf: today, calendar: calendar
    )
    return FormGraphView(graph: graph, shownPeriod: today...calendar.date(byAdding: .day, value: 6, to: today)!)
        .padding()
        .preferredColorScheme(.dark)
}
