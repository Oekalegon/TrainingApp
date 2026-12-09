import Charts
import SwiftUI
import TrainingCore

/// The splits on the pace card as bars over the pace chart's own axis (IOS-138): each bar spans the time its split took,
/// so a slow split is wide, and is as high as the split's pace is on the pace chart. Each bar is bluer the faster
/// its split, from the fastest at full strength to the slowest at a fifth of it. Every bar fades to nothing at the bottom, like the area under the pace line.
struct ActivitySplitsTimeChart: View {
    let viewModel: ActivityDetailViewModel
    let splits: [ActivitySplit]
    let measure: ActivityPaceMeasure
    var system: DistanceSystem = .deviceDefault

    /// A bar and the stretch of the activity it covers, in seconds since it began.
    struct Bar: Identifiable, Equatable {
        let split: ActivitySplit
        let start: Double
        let end: Double
        var id: Int { split.id }
    }

    /// The bars of `splits`: each from where the track reached the split's first metre to where it reached its last.
    /// A split the track does not reach is left out.
    static func bars(of splits: [ActivitySplit], on track: ActivityDistanceTrack) -> [Bar] {
        var covered = 0.0
        var bars: [Bar] = []
        for split in splits {
            let end = covered + split.meters
            if let from = track.elapsed(atMeters: covered), let to = track.elapsed(atMeters: min(end, track.totalMeters)), to > from {
                bars.append(Bar(split: split, start: from, end: to))
            }
            covered = end
        }
        return bars
    }

    var body: some View {
        let data = viewModel.chartData
        let domain = data.plottedPaceDomain(in: measure) ?? 0...1
        let marks = SplitBarMarks(
            bars: Self.bars(of: splits, on: viewModel.distanceTrack), measure: measure, domain: domain,
            splits: splits, gap: max(data.duration, 1) * 0.002)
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
            .accessibilityValue(splits.map { "\($0.id): \(measure.text($0.value))" }.joined(separator: ", "))
    }
}

/// The bars of ``ActivitySplitsTimeChart``: from the pace chart's baseline up to the split's pace, fading to nothing at the
/// bottom; each bar is bluer the faster its split, from the fastest at full strength to the slowest at a fifth of it.
private struct SplitBarMarks: ChartContent {
    let bars: [ActivitySplitsTimeChart.Bar]
    let measure: ActivityPaceMeasure
    let domain: ClosedRange<Double>
    let splits: [ActivitySplit]
    /// The opacity of the slowest split's bar; the fastest's is 1.
    static let faintest = 0.2
    /// Space between neighbouring bars, in seconds.
    let gap: Double

    var body: some ChartContent {
        ForEach(bars) { bar in
            let from: Double = bar.start + gap
            let to: Double = max(bar.end - gap, from)
            let base: Double = domain.lowerBound
            let top: Double = top(of: bar)
            RectangleMark(
                xStart: PlottableValue.value("Start", from), xEnd: PlottableValue.value("End", to),
                yStart: PlottableValue.value("Base", base), yEnd: PlottableValue.value("Pace", top)
            )
            .foregroundStyle(fill(for: bar))
        }
    }

    private func top(of bar: ActivitySplitsTimeChart.Bar) -> Double {
        min(max(measure.plotted(bar.split.value), domain.lowerBound), domain.upperBound)
    }

    private func fill(for bar: ActivitySplitsTimeChart.Bar) -> LinearGradient {
        // From the slowest split's faint to the fastest's solid.
        let opacity = Self.faintest + (1 - Self.faintest) * measure.relativeStrength(of: bar.split.value, in: splits)
        return LinearGradient(
            colors: [Color.blue.opacity(opacity), Color.blue.opacity(0)], startPoint: .top, endPoint: .bottom)
    }
}
