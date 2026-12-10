import Charts
import SwiftUI
import TrainingCore

/// Bars over the pace chart's own time axis, for the splits (IOS-138) and the plan's steps (IOS-141): each spans the time
/// it took, so a slow one is wide, and is as high as its pace is on the pace chart. Each is bluer the faster it was, from
/// full strength to a fifth of it, and fades to nothing at the bottom, like the area under the pace line.
struct ActivityBarsTimeChart: View {
    let viewModel: ActivityDetailViewModel
    let bars: [ActivityBar]
    let measure: ActivityPaceMeasure
    /// What VoiceOver calls the chart, and what it reads for it.
    let label: LocalizedStringKey
    let spokenValue: String
    var system: DistanceSystem = .deviceDefault

    var body: some View {
        let data = viewModel.chartData
        let domain = Self.domain(data.plottedPaceDomain(in: measure) ?? 0...1, holding: bars.map { measure.plotted($0.value) })
        let marks = BarMarks(bars: bars, measure: measure, domain: domain, gap: max(data.duration, 1) * 0.002)
        return Chart { marks }
            .chartXScale(domain: 0...max(data.duration, 1))
            .chartYScale(domain: domain)
            .chartXAxis { activityTimeAxis(duration: data.duration, distance: viewModel.distanceTrack) }
            .activityTimeAxisLine()
            .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
            .chartYAxis(.hidden)
            .frame(height: 90)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(spokenValue)
    }

    /// The pace chart's domain, lowered where a bar is slower than it reaches (a walked recovery), so every bar keeps some
    /// height.
    static func domain(_ pace: ClosedRange<Double>, holding values: [Double]) -> ClosedRange<Double> {
        guard let slowest = values.min() else { return pace }
        let floor = slowest - (pace.upperBound - pace.lowerBound) * 0.1
        return min(pace.lowerBound, floor)...pace.upperBound
    }
}

/// The bars of ``ActivityBarsTimeChart``: from the chart's baseline up to the pace.
private struct BarMarks: ChartContent {
    let bars: [ActivityBar]
    let measure: ActivityPaceMeasure
    let domain: ClosedRange<Double>
    /// Space between neighbouring bars, in seconds.
    let gap: Double
    /// The opacity of the slowest bar; the fastest's is 1.
    static let faintest = 0.2

    var body: some ChartContent {
        ForEach(bars) { bar in
            let from: Double = bar.span.lowerBound + gap
            let to: Double = max(bar.span.upperBound - gap, from)
            let base: Double = domain.lowerBound
            let top: Double = min(max(measure.plotted(bar.value), domain.lowerBound), domain.upperBound)
            RectangleMark(
                xStart: PlottableValue.value("Start", from), xEnd: PlottableValue.value("End", to),
                yStart: PlottableValue.value("Base", base), yEnd: PlottableValue.value("Pace", top)
            )
            .foregroundStyle(fill(strength: bar.strength))
        }
    }

    private func fill(strength: Double) -> LinearGradient {
        let opacity = Self.faintest + (1 - Self.faintest) * strength
        return LinearGradient(
            colors: [Color.blue.opacity(opacity), Color.blue.opacity(0)], startPoint: .top, endPoint: .bottom)
    }
}
