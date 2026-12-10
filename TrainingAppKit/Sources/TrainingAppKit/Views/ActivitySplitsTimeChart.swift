import Charts
import SwiftUI
import TrainingCore

/// The splits on the splits card as bars over the pace chart's own axis (IOS-138): each bar spans the time its split took,
/// so a slow split is wide, and is as high as the split's pace is on the pace chart. Each bar is bluer the faster its split,
/// from the fastest at full strength to the slowest at a fifth of it, and fades to nothing at the bottom, like the area
/// under the pace line.
struct ActivitySplitsTimeChart: View {
    let viewModel: ActivityDetailViewModel
    /// The splits with where each was run, from ``ActivityDetailViewModel/splitRows(measure:)``.
    let rows: [ActivitySplitRow]
    let measure: ActivityPaceMeasure
    var system: DistanceSystem = .deviceDefault

    var body: some View {
        let data = viewModel.chartData
        let domain = data.plottedPaceDomain(in: measure) ?? 0...1
        let marks = SplitBarMarks(
            rows: rows, measure: measure, domain: domain, gap: max(data.duration, 1) * 0.002)
        return Chart { marks }
            .chartXScale(domain: 0...max(data.duration, 1))
            .chartYScale(domain: domain)
            .chartXAxis { activityTimeAxis(duration: data.duration, distance: viewModel.distanceTrack) }
            .activityTimeAxisLine()
            .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
            .chartYAxis(.hidden)
            .frame(height: 90)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Splits")
            .accessibilityValue(rows.map { "\($0.id): \(measure.text($0.split.value))" }.joined(separator: ", "))
    }
}

/// The bars of ``ActivitySplitsTimeChart``: from the pace chart's baseline up to the split's pace.
private struct SplitBarMarks: ChartContent {
    let rows: [ActivitySplitRow]
    let measure: ActivityPaceMeasure
    let domain: ClosedRange<Double>
    /// Space between neighbouring bars, in seconds.
    let gap: Double
    /// The opacity of the slowest split's bar; the fastest's is 1.
    static let faintest = 0.2

    var body: some ChartContent {
        ForEach(rows.filter { $0.span != nil }) { row in
            let span = row.span ?? 0...0
            let from: Double = span.lowerBound + gap
            let to: Double = max(span.upperBound - gap, from)
            let base: Double = domain.lowerBound
            let top: Double = top(of: row)
            RectangleMark(
                xStart: PlottableValue.value("Start", from), xEnd: PlottableValue.value("End", to),
                yStart: PlottableValue.value("Base", base), yEnd: PlottableValue.value("Pace", top)
            )
            .foregroundStyle(fill(for: row))
        }
    }

    private func top(of row: ActivitySplitRow) -> Double {
        min(max(measure.plotted(row.split.value), domain.lowerBound), domain.upperBound)
    }

    private func fill(for row: ActivitySplitRow) -> LinearGradient {
        // From the slowest split's faint to the fastest's solid.
        let strength = measure.relativeStrength(of: row.split.value, in: rows.map(\.split))
        let opacity = Self.faintest + (1 - Self.faintest) * strength
        return LinearGradient(
            colors: [Color.blue.opacity(opacity), Color.blue.opacity(0)], startPoint: .top, endPoint: .bottom)
    }
}
