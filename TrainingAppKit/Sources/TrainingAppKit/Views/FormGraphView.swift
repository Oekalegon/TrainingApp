import Charts
import SwiftUI
import TrainingCore

/// The form graph of the iPhone's form card (IOS-103, see `docs/design/ios-redesign.md`): fitness and the zone
/// bands that follow fatigue, both averaged over two weeks, with the line in the colour of the zone of that average,
/// and circles for the own form of today and of the days with something done or planned.
///
/// After today the bands are fainter; the line and circles keep their colours. Today has a rule and a larger circle, and the
/// micro-cycle shown can be marked. It draws what ``FormGraph`` holds and loads nothing; the card around it names the zone, since the colour
/// mustn't be the only sign.
struct FormGraphView: View {
    let graph: FormGraph
    /// The first to the last day of the micro-cycle to mark; `nil` marks none.
    var shownPeriod: ClosedRange<Date>? = nil

    static let plotHeight: CGFloat = 170

    private static let pastBandOpacity = 0.14
    private static let futureBandOpacity = 0.06
    /// With Increase Contrast on, the bands are this much stronger and the days' circles larger.
    private static let contrastBandBoost = 1.8
    private static let contrastCircleBoost: CGFloat = 1.4
    /// A fading band starts stronger than the others, or little of it would be left to see.
    private static let fadingBandBoost = 1.7
    private static let dateLineStyle = StrokeStyle(lineWidth: 1, dash: [3, 3])
    private static let fitnessStyle = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
    private static let todaySize: CGFloat = 8
    private static let todayBorder: CGFloat = 2.25
    /// Across the whole glow around today's circle.
    private static let glowSize: CGFloat = 16
    private static let lineWidth: CGFloat = 3.5
    private static let markerBorder: CGFloat = 0.75
    /// The colour inside a day's circle is as wide as the fitness line it sits on or beside; the border is around it.
    private static let markerSize = lineWidth
    /// How far a day's circle reaches from its middle, with room for the smoothed edge.
    private static let circleRoom = markerSize * contrastCircleBoost / 2 + markerBorder + 1

    @ScaledMetric(relativeTo: .caption2) private var labelHeight: CGFloat = 16
    /// How close a label's middle may come to the graph's ends: about half its width.
    @ScaledMetric(relativeTo: .caption2) private var labelInset: CGFloat = 20
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.colorSchemeContrast) private var contrast

    /// The largest text size with room for a date under every line.
    private static let largestTextWithAllDates = DynamicTypeSize.xLarge
    /// The labels stop growing here: they belong to a graph of a fixed height, and VoiceOver says the dates.
    private static let largestLabelText = DynamicTypeSize.accessibility1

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
            bands(in: domain)
            dateLines
            fitnessLine
        }
        .chartXScale(domain: graph.window)
        .chartYScale(domain: domain)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        // The bands reach beyond the vertical range, which fits the fitness line and the circles.
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let plotFrame = proxy.plotFrame {
                    marks(proxy: proxy, plotArea: geometry[plotFrame])
                }
            }
        }
    }

    // Each kind of mark has a builder and a function of its own, and their values are typed: otherwise the compiler
    // can't type-check them in time, as it didn't on CI.
    @ChartContentBuilder
    private func bands(in domain: ClosedRange<Double>) -> some ChartContent {
        let fades: [TSBZone: FormGraphBandFade] = Dictionary(uniqueKeysWithValues: TSBZone.allCases.compactMap { zone in
            graph.bandFade(of: zone, in: domain).map { (zone, $0) }
        })
        ForEach(graph.bandPoints(in: domain)) { point in
            bandMark(point, fade: fades[point.zone])
        }
    }

    private func bandMark(_ point: FormGraphBandPoint, fade: FormGraphBandFade?) -> some ChartContent {
        let day: PlottableValue<Date> = .value("Day", point.day)
        let from: PlottableValue<Double> = .value("From", point.range.lowerBound)
        let to: PlottableValue<Double> = .value("To", point.range.upperBound)
        let series: PlottableValue<String> = .value("Band", point.series)
        let base: Double = point.isFuture ? Self.futureBandOpacity : Self.pastBandOpacity
        let opacity: Double = contrast == .increased ? base * Self.contrastBandBoost : base
        let boost: Double = fade == nil ? 1 : Self.fadingBandBoost
        let style: AnyShapeStyle = Self.bandStyle(point.zone.color.opacity(opacity * boost), fade: fade)
        return AreaMark(x: day, yStart: from, yEnd: to, series: series)
            .foregroundStyle(style)
            // A fade's heights are the plot's, not those of one area, which past and future each have their own.
            .alignsMarkStylesWithPlotArea(fade != nil)
    }

    private static func bandStyle(_ color: Color, fade: FormGraphBandFade?) -> AnyShapeStyle {
        guard let fade else { return AnyShapeStyle(color) }
        return AnyShapeStyle(LinearGradient(
            colors: [color, color.opacity(0)],
            startPoint: UnitPoint(x: 0.5, y: fade.solid), endPoint: UnitPoint(x: 0.5, y: fade.clear)
        ))
    }

    @ChartContentBuilder
    private var dateLines: some ChartContent {
        // Without figures the lines would only cross "No Form Data".
        ForEach(graph.days.isEmpty ? [] : graph.dateLines) { line in
            dateLineMark(line)
        }
    }

    private func dateLineMark(_ line: FormGraphDateLine) -> some ChartContent {
        let x: PlottableValue<Date> = .value("Week", line.date)
        let color: Color = Color.primary.opacity(0.22)
        return RuleMark(x: x)
            .foregroundStyle(color)
            .lineStyle(Self.dateLineStyle)
    }

    @ChartContentBuilder
    private var fitnessLine: some ChartContent {
        ForEach(graph.lineParts) { part in
            ForEach(part.points, id: \.date) { point in
                fitnessMark(point, of: part)
            }
        }
    }

    private func fitnessMark(_ point: FormGraphLinePart.Point, of part: FormGraphLinePart) -> some ChartContent {
        let x: PlottableValue<Date> = .value("Day", point.date)
        let y: PlottableValue<Double> = .value("Fitness", point.fitness)
        let series: PlottableValue<String> = .value("Line", "fitness \(part.id)")
        let color: Color = part.zone.color
        return LineMark(x: x, y: y, series: series)
            .foregroundStyle(color)
            .lineStyle(Self.fitnessStyle)
    }

    /// The marked micro-cycle, today's rule and the days' circles, drawn over the plot, whose clipping misses them.
    @ViewBuilder
    private func marks(proxy: ChartProxy, plotArea: CGRect) -> some View {
        // Without figures there is nothing to mark, and the highlight would cross "No Form Data".
        if !graph.days.isEmpty, let shownPeriod, let highlight = graph.highlight(of: shownPeriod),
           let start = proxy.position(forX: highlight.lowerBound), let end = proxy.position(forX: highlight.upperBound) {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.primary.opacity(0.08))
                .frame(width: end - start, height: plotArea.height)
                .position(x: plotArea.minX + (start + end) / 2, y: plotArea.midY)
        }
        if graph.position(of: graph.today) != nil, let x = proxy.position(forX: graph.today) {
            Rectangle()
                .fill(Color.primary.opacity(0.5))
                .frame(width: 1, height: plotArea.height)
                .position(x: plotArea.minX + x, y: plotArea.midY)
        }
        let today = graph.markers.first { $0.day == graph.today }
        let center: CGPoint? = today.flatMap { marker in
            guard let x = proxy.position(forX: marker.day), let y = proxy.position(forY: marker.value) else {
                return nil
            }
            return CGPoint(x: plotArea.minX + x, y: plotArea.minY + y)
        }
        // The glow lies under the other circles, so that those close to today stay sharp.
        if today != nil, let center {
            glow
                .position(center)
        }
        dayCircles(proxy: proxy, plotArea: plotArea)
        if let today, let center {
            Circle()
                .fill(Color.black)
                .strokeBorder(today.zone.color, lineWidth: Self.todayBorder)
                .frame(width: Self.todaySize, height: Self.todaySize)
                .position(center)
        }
    }

    /// The white light around today's circle: strongest at its edge and gone at the glow's, like a star's. It adds
    /// its light to what lies below it.
    private var glow: some View {
        let gradient = Gradient(stops: [
            .init(color: .white.opacity(0.9), location: 0),
            .init(color: .white.opacity(0.3), location: 0.35),
            .init(color: .white.opacity(0), location: 1),
        ])
        return Circle()
            .fill(RadialGradient(
                gradient: gradient, center: .center, startRadius: Self.todaySize / 2, endRadius: Self.glowSize / 2
            ))
            .frame(width: Self.glowSize, height: Self.glowSize)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }

    /// The circles of the days other than today, which has its larger one. Drawn on one canvas rather than as a view
    /// each: there can be one for every day of the window, and the week swipe draws three graphs. The canvas reaches
    /// ``circleRoom`` beyond the graph, or the circles of the first and last day would be cut in half.
    private func dayCircles(proxy: ChartProxy, plotArea: CGRect) -> some View {
        let circles: [(center: CGPoint, marker: FormGraphMarker)] = graph.markers
            .filter { $0.day != graph.today }
            .compactMap { marker in
                guard let x = proxy.position(forX: marker.day), let y = proxy.position(forY: marker.value) else {
                    return nil
                }
                return (CGPoint(x: plotArea.minX + x + Self.circleRoom, y: plotArea.minY + y + Self.circleRoom), marker)
            }
        let colorSize = contrast == .increased ? Self.markerSize * Self.contrastCircleBoost : Self.markerSize
        return Canvas { context, _ in
            for (center, marker) in circles {
                // The border is drawn half to either side of the path, which lies outside the colour by that half.
                let size = colorSize + Self.markerBorder
                let circle = Path(ellipseIn: CGRect(
                    x: center.x - size / 2, y: center.y - size / 2, width: size, height: size
                ))
                context.fill(circle, with: .color(marker.zone.color))
                context.stroke(circle, with: .color(.black), lineWidth: Self.markerBorder)
            }
        }
        .padding(-Self.circleRoom)
        .allowsHitTesting(false)
    }

    /// The weeks' first days below their lines, and "Today" below its rule;
    /// ``FormGraph/labeledDateLines(isLargeText:)`` says which of the dates there is room for.
    private var dateLabels: some View {
        let today = graph.position(of: graph.today)
        let lines = graph.labeledDateLines(isLargeText: textSize > Self.largestTextWithAllDates)
        // A date with its year is about half as wide again.
        let inset = min(labelInset * (graph.showsYears ? 1.5 : 1), 48)
        return GeometryReader { geometry in
            let middle = geometry.size.height / 2
            func x(_ position: Double) -> CGFloat {
                min(max(position * geometry.size.width, inset), geometry.size.width - inset)
            }
            return ZStack {
                ForEach(lines) { line in
                    if let position = graph.position(of: line.date) {
                        Text(graph.axisText(line.day))
                            .fixedSize()
                            .position(x: x(position), y: middle)
                    }
                }
                if let today {
                    Text("Today")
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                        .fixedSize()
                        .position(x: x(today), y: middle)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .frame(height: min(labelHeight, 34))
        .font(.caption2)
        .foregroundStyle(.secondary)
        .dynamicTypeSize(...Self.largestLabelText)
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
