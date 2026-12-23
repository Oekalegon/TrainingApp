import Charts
import SwiftUI
import TrainingCore

/// The best efforts chart in the activity's Pace section (IOS-140): the standard distances the run holds down the side,
/// left of a y axis that isn't drawn, the time each effort took at the start of its row, and a horizontal bar on a shared
/// pace axis that ends in an arrowhead at the effort's pace, followed by that pace. A bar fades in from the left, brighter
/// the faster like the splits, from its own starting place (``ActivityBestEffortRow/plottedSpans(of:measure:)``).
/// Tapping a distance highlights where the effort was on the pace chart above (`highlighted`); tapping it again clears that.
struct ActivityBestEffortsView: View {
    let rows: [ActivityBestEffortRow]
    let measure: ActivityPaceMeasure
    @Binding var highlighted: BestEffortDistance?

    @ScaledMetric(relativeTo: .subheadline) private var rowHeight = 30.0
    /// The widths of the distance names: most are short, the marathons' need more.
    @ScaledMetric(relativeTo: .subheadline) private var shortTitleWidth = 50.0
    @ScaledMetric(relativeTo: .subheadline) private var marathonTitleWidth = 70.0
    @ScaledMetric(relativeTo: .subheadline) private var halfMarathonTitleWidth = 108.0
    /// The room the plot keeps before the bars, where their times start (a bar may run under its time), and after them for
    /// the pace.
    @ScaledMetric(relativeTo: .subheadline) private var startRoom = 20.0
    @ScaledMetric(relativeTo: .subheadline) private var paceRoom = 40.0
    /// The width the time is laid out in, enough for one with hours.
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth = 72.0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Best Efforts (\(measure.unitText))")
                    // Without the unit, which VoiceOver would read as "slash": each bar says its own.
                    .accessibilityLabel("Best Efforts")
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let selected = rows.first(where: { $0.id == highlighted }) {
                    Text(selected.spanText).monospacedDigit().lineLimit(1).accessibilityHidden(true)
                }
            }
            .appFont(.caption).foregroundStyle(.secondary)
            chart
                // A chart's bars can't be pressed with VoiceOver, so it gets a button per distance instead.
                .accessibilityRepresentation { buttons }
        }
        .padding(.vertical, 4)
    }

    /// Wide enough for the longest distance name shown.
    private var titleWidth: Double {
        if rows.contains(where: { $0.id == .halfMarathon }) { return halfMarathonTitleWidth }
        return rows.contains { $0.id == .marathon } ? marathonTitleWidth : shortTitleWidth
    }

    private var chart: some View {
        let domain = ActivityBestEffortRow.plottedDomain(of: rows, measure: measure)
        let ticks = ActivityBestEffortRow.plottedTicks(in: domain, measure: measure)
        let spans = ActivityBestEffortRow.plottedSpans(of: rows, measure: measure)
        let titles = rows.map(\.id.title)
        let byTitle = Dictionary(uniqueKeysWithValues: rows.map { ($0.id.title, $0) })
        // The distance and the time are one view, so they share a line with each other and the bar. (Labels of the y axis
        // were drawn half a row above their bars on a phone.)
        let labelGap = 12.0
        let labelWidth = titleWidth + labelGap + timeWidth
        let barsStart = titleWidth + startRoom
        return Chart(rows) { row in
            // The time stands before the bars, over its bar if that reaches there; the point they hang on isn't drawn.
            PointMark(x: .value("Start", domain.lowerBound), y: .value("Distance", row.id.title))
                .opacity(0)
                .annotation(position: .overlay, alignment: .center, spacing: 0) {
                    HStack(spacing: labelGap) {
                        Text(row.id.title)
                            .foregroundStyle(Color.primary)
                            .frame(width: titleWidth, alignment: .trailing)
                        Text(WorkoutBlockCard.durationText(row.seconds))
                            .foregroundStyle(WorkoutColors.duration)
                            .frame(width: timeWidth, alignment: .leading)
                    }
                    .appFont(.subheadline).monospacedDigit()
                    .lineLimit(1)
                    // The text grows a bit faster than the widths do.
                    .minimumScaleFactor(0.8)
                    // Its own size: the mark it hangs on has none to offer.
                    .fixedSize()
                    // From the chart's leading edge: the point is `barsStart` into the plot.
                    .offset(x: labelWidth / 2 - barsStart)
                }
            BarMark(
                xStart: .value("Start", spans[row.id]?.lowerBound ?? domain.lowerBound),
                xEnd: .value("Pace", measure.plotted(row.value)),
                y: .value("Distance", row.id.title), height: .fixed(18)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [Color.blue.opacity(0), Color.blue.opacity(ActivityBar.opacity(strength: row.strength))],
                    startPoint: .leading, endPoint: .trailing))
            .clipShape(ArrowBar())
            .opacity(highlighted == nil || highlighted == row.id ? 1 : 0.35)
        }
        .chartXScale(domain: domain, range: .plotDimension(startPadding: barsStart, endPadding: paceRoom))
        .chartYScale(domain: titles)
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                // No gridlines: they would cross the paces written after the bars.
                AxisTick()
                AxisValueLabel {
                    if let plotted = value.as(Double.self) { Text(measure.figureText(measure.plotted(plotted))) }
                }
            }
        }
        .chartYAxis(.hidden)
        // The paces after the arrows are placed here, not as the bars' annotations: the Mac's info panel didn't show
        // those.
        .chartOverlay { proxy in
            GeometryReader { geometry in
                if let anchor = proxy.plotFrame {
                    let plot = geometry[anchor]
                    ForEach(rows) { row in
                        if let x = proxy.position(forX: measure.plotted(row.value)),
                           let y = proxy.position(forY: row.id.title) {
                            Text(measure.figureText(row.value))
                                .appFont(.subheadline).monospacedDigit().foregroundStyle(Color.blue)
                                .fixedSize()
                                .opacity(highlighted == nil || highlighted == row.id ? 1 : 0.35)
                                // Starting just past the tip.
                                .frame(width: 0, alignment: .leading)
                                .position(x: plot.minX + x + 4, y: plot.minY + y)
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
        // The whole row is the target, labels included.
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let frame = proxy.plotFrame,
                              let title: String = proxy.value(atY: location.y - geometry[frame].minY),
                              let row = byTitle[title]
                        else { return }
                        toggle(row.id)
                    }
            }
        }
        .frame(height: CGFloat(rows.count) * rowHeight + 24)
    }

    private var buttons: some View {
        VStack {
            ForEach(rows) { row in
                Button("Best \(row.id.spokenTitle)") { toggle(row.id) }
                    .accessibilityValue(row.spokenValue(measure: measure))
                    .accessibilityAddTraits(highlighted == row.id ? .isSelected : [])
                    .accessibilityHint("Highlights it on the \(measure.style == .pace ? "pace" : "speed") chart")
            }
        }
    }

    private func toggle(_ distance: BestEffortDistance) {
        highlighted = highlighted == distance ? nil : distance
    }
}

/// A bar ending in an arrowhead point: straight until half its height from the end, then to a point in the middle.
struct ArrowBar: Shape {
    func path(in rect: CGRect) -> Path {
        let head = min(rect.height / 2, rect.width)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - head, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - head, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
