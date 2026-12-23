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
    /// The spacing of the stack the chart and its table are in, which makes up part of the gap between them.
    let stackSpacing: CGFloat
    /// The split or step highlighted from the table under the chart.
    var highlight: (id: Int, span: ClosedRange<Double>, name: String)? = nil
    /// Whether the table comes straight after this chart, so it is spaced from it; `false` for a chart with another chart
    /// under it, which the stack's own spacing separates (IOS-133).
    var isLast = true
    /// The bars' colour: the pace chart's blue, or the grade-adjusted pace's cyan (IOS-133).
    var tint: Color = .blue
    /// Told the bar that was clicked; `nil` for a chart whose clicks aren't its own.
    var onSelectBar: ((Int) -> Void)? = nil

    /// From a chart down to what is listed under it, the same in the splits, planned workout and pace cards.
    static let gapToTable: CGFloat = 24
    /// The pace card's chart and best efforts are list rows of their own, each padded by 4 points: what each row's inset
    /// adds on its side to make up ``gapToTable``.
    static let rowInsetToTable = (gapToTable - 8) / 2

    var body: some View {
        let data = viewModel.chartData
        let pace = data.plottedPaceDomain(in: measure) ?? 0...1
        let domain = Self.domain(
            pace, holding: bars.map { measure.plotted($0.value) },
            slowestShown: ActivityBar.slowestShown(pace, measure: measure))
        let marks = BarMarks(
            bars: bars, measure: measure, domain: domain, gap: max(data.duration, 1) * 0.002, highlightedID: highlight?.id,
            tint: tint)
        return Chart {
            ActivityStretchMarks(span: highlight?.span)
            marks
        }
            .chartXScale(domain: 0...max(data.duration, 1))
            .chartYScale(domain: domain)
            .chartXAxis { activityTimeAxis(duration: data.duration, distance: viewModel.distanceTrack) }
            .activityTimeAxisLine()
            .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
            .chartYAxis(.hidden)
            .chartOverlay { proxy in
                if let onSelectBar {
                    GeometryReader { geometry in
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { location in
                                guard let frame = proxy.plotFrame,
                                      let elapsed: Double = proxy.value(atX: location.x - geometry[frame].minX),
                                      let id = Self.bar(at: elapsed, in: bars)
                                else { return }
                                onSelectBar(id)
                            }
                    }
                }
            }
            .activityChartSizing(height: 90)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(spokenValue + (highlight.map { ", \($0.name) highlighted" } ?? ""))
            .padding(.bottom, isLast ? Self.gapToTable - stackSpacing : 0)
    }

    /// The bar over the moment `elapsed`, however low it is; `nil` between them.
    static func bar(at elapsed: Double, in bars: [ActivityBar]) -> Int? {
        bars.first { $0.span.contains(elapsed) }?.id
    }

    /// The pace chart's domain, so a bar is as high as its pace is on the line. Only where a bar is at or under the bottom
    /// (a walked recovery) is it lowered to hold it, and never further than `slowestShown`.
    static func domain(_ pace: ClosedRange<Double>, holding values: [Double], slowestShown: Double) -> ClosedRange<Double> {
        guard let slowest = values.min(), slowest <= pace.lowerBound else { return pace }
        let floor = max(slowest, slowestShown) - (pace.upperBound - pace.lowerBound) * 0.1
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
    var highlightedID: Int? = nil
    var tint: Color = .blue
    /// The least height of a bar, as a share of the chart's, so a stop still shows.
    static let least = 0.04

    var body: some ChartContent {
        ForEach(bars) { bar in
            let from: Double = bar.span.lowerBound + gap
            let to: Double = max(bar.span.upperBound - gap, from)
            let base: Double = domain.lowerBound
            let lowest: Double = base + (domain.upperBound - base) * Self.least
            let top: Double = min(max(measure.plotted(bar.value), lowest), domain.upperBound)
            RectangleMark(
                xStart: PlottableValue.value("Start", from), xEnd: PlottableValue.value("End", to),
                yStart: PlottableValue.value("Base", base), yEnd: PlottableValue.value("Pace", top)
            )
            .foregroundStyle(fill(strength: bar.strength))
            .opacity(highlightedID == nil || highlightedID == bar.id ? 1 : 0.35)
        }
    }

    private func fill(strength: Double) -> LinearGradient {
        LinearGradient(
            colors: [tint.opacity(ActivityBar.opacity(strength: strength)), tint.opacity(0)],
            startPoint: .top, endPoint: .bottom)
    }
}

/// The band over the stretch that is highlighted on a chart, as the pace chart marks a best effort.
struct ActivityStretchMarks: ChartContent {
    /// In seconds since the activity began; `nil` for no highlight.
    let span: ClosedRange<Double>?

    var body: some ChartContent {
        if let span {
            RectangleMark(xStart: .value("Start", span.lowerBound), xEnd: .value("End", span.upperBound))
                .foregroundStyle(Color.blue.opacity(0.3))
            RuleMark(x: .value("Start", span.lowerBound)).foregroundStyle(Color.blue)
            RuleMark(x: .value("End", span.upperBound)).foregroundStyle(Color.blue)
        }
    }
}
