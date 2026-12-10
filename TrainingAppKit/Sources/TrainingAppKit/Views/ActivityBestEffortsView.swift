import Charts
import SwiftUI
import TrainingCore

/// The best efforts chart in the activity's Pace section (IOS-140): the standard distances the run holds down the side,
/// each with its time and pace under it, in the colors of the splits table, and a horizontal bar on a shared pace axis,
/// further to the right the faster, ending in an arrowhead and fading in from the left to the pace blue. Tapping a
/// distance highlights where the effort was on the pace chart above (`highlighted`); tapping it again clears that.
struct ActivityBestEffortsView: View {
    let rows: [ActivityBestEffortRow]
    let measure: ActivityPaceMeasure
    @Binding var highlighted: BestEffortDistance?

    @ScaledMetric(relativeTo: .subheadline) private var rowHeight = 38.0
    @ScaledMetric(relativeTo: .subheadline) private var titleWidth = 112.0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Best Efforts").accessibilityAddTraits(.isHeader)
                Spacer()
                if let selected = rows.first(where: { $0.id == highlighted }) {
                    Text(selected.spanText).monospacedDigit().accessibilityHidden(true)
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            chart
                // A chart's bars can't be pressed with VoiceOver, so it gets a button per distance instead.
                .accessibilityRepresentation { buttons }
        }
        .padding(.vertical, 4)
    }

    private var chart: some View {
        let domain = ActivityBestEffortRow.plottedDomain(of: rows, measure: measure)
        let figures = measure.style == .pace ? (-domain.upperBound)...(-domain.lowerBound) : domain
        let ticks = ActivityChartData.niceTicks(in: figures, steps: measure.tickSteps, maximumCount: 4)
            .map { measure.plotted($0) }
        let titles = rows.map(\.id.title)
        let byTitle = Dictionary(uniqueKeysWithValues: rows.map { ($0.id.title, $0) })
        return Chart(rows) { row in
            BarMark(
                xStart: .value("Base", domain.lowerBound), xEnd: .value("Pace", measure.plotted(row.value)),
                y: .value("Distance", row.id.title), height: .fixed(18)
            )
            .foregroundStyle(
                LinearGradient(colors: [Color.blue.opacity(0), Color.blue], startPoint: .leading, endPoint: .trailing))
            .clipShape(ArrowBar())
            .opacity(highlighted == nil || highlighted == row.id ? 1 : 0.35)
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: titles)
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let plotted = value.as(Double.self) { Text(measure.figureText(measure.plotted(plotted))) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(preset: .aligned, position: .leading, values: titles) { value in
                AxisValueLabel(horizontalSpacing: 8) {
                    if let title = value.as(String.self), let row = byTitle[title] {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(title).font(.subheadline).foregroundStyle(Color.primary)
                            HStack(spacing: 6) {
                                Text(WorkoutBlockCard.durationText(row.seconds)).foregroundStyle(WorkoutColors.duration)
                                Text(measure.text(row.value)).foregroundStyle(Color.blue)
                            }
                            .font(.caption)
                        }
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: titleWidth, alignment: .leading)
                    }
                }
            }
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
