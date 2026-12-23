import Charts
import SwiftUI
import TrainingCore

/// The grade-adjusted pace of a hilly run under the pace card's best efforts (IOS-133): its average, then its line on the
/// pace chart's time axis, in the axis range the pace line shares so the two are as high or as low as they are against
/// each other. Also in the pace detail screen.
struct ActivityGradeAdjustedChart: View {
    let viewModel: ActivityDetailViewModel
    let gradeAdjusted: ActivityGradeAdjusted
    let measure: ActivityPaceMeasure
    var system: DistanceSystem = .deviceDefault
    /// The moment under the pointer or finger on a detail screen, shared with the pace graph so both mark it. With it the
    /// graph looks as that one does: tall, with its values on the axis. `nil` for the small graph that is a button.
    var selection: Binding<Double?>? = nil

    private var selectedElapsed: Double? { selection?.wrappedValue }

    private var selectedPoint: ActivityChartData.Point? {
        selectedElapsed.flatMap { elapsed in
            gradeAdjusted.points.min { abs($0.elapsed - elapsed) < abs($1.elapsed - elapsed) }
        }
    }

    /// The selected reading's figure, from the value before it was drawn at the axis's edge.
    private var selectedValue: Double? {
        selectedPoint.map { measure.value(secondsPerKilometer: $0.unclamped ?? $0.value) }
    }

    private var title: String { measure.style == .pace ? "Pace" : "Speed" }

    var body: some View {
        if let selection {
            VStack(alignment: .leading, spacing: 10) {
                readout
                chart(lineWidth: 2)
                    .chartYAxis { paceValueAxis(domain: gradeAdjusted.plottedDomain(in: measure), measure: measure) }
                    .chartXSelection(value: selection)
                    .activityChartSizing(height: 240)
                    .modifier(spoken)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                // One column, not four: the figure is alone, and its label, written out as the splits card writes it, is
                // too long for a quarter of the card.
                ActivityFigureColumns(columns: 1) {
                    ActivityFigure(
                        label: "Average Grade-Adjusted \(title)", value: gradeAdjusted.averageText(in: measure),
                        font: .title3)
                }
                chart(lineWidth: nil)
                    .chartYAxis(.hidden)
                    .activityChartSizing(height: 90)
                    .modifier(spoken)
            }
            .padding(.vertical, 4)
        }
    }

    /// As the pace graph's: what is under the finger, or the average when nothing is.
    private var readout: some View {
        HStack(alignment: .lastTextBaseline, spacing: 16) {
            if let selectedPoint, let selectedValue {
                ActivityFigure(label: title, value: measure.text(selectedValue), font: .title2)
                Spacer()
                Text(Duration.seconds(selectedPoint.elapsed).formatted(.time(pattern: .hourMinuteSecond)))
                    .appFont(.callout).monospacedDigit().foregroundStyle(.secondary)
            } else {
                ActivityFigureColumns {
                    ActivityFigure(label: "Average", value: gradeAdjusted.averageText(in: measure), font: .title2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func chart(lineWidth: CGFloat?) -> some View {
        let data = viewModel.chartData
        let domain = gradeAdjusted.plottedDomain(in: measure)
        return Chart {
            if let lineWidth {
                ActivityStepMarks(steps: data.steps, showsBands: false)
                ActivityPaceLineMarks(
                    points: gradeAdjusted.points, base: domain.lowerBound, measure: measure,
                    lineWidth: lineWidth, tint: .cyan)
            } else {
                ActivityPaceLineMarks(points: gradeAdjusted.points, base: domain.lowerBound, measure: measure, tint: .cyan)
            }
            if let selectedPoint, let selectedValue {
                RuleMark(x: .value("Time", selectedPoint.elapsed))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Time", selectedPoint.elapsed), y: .value("Pace", measure.plotted(selectedValue)))
                    .foregroundStyle(.cyan)
            }
        }
        .chartXScale(domain: 0...max(data.duration, 1))
        .chartYScale(domain: domain)
        .chartXAxis { activityTimeAxis(duration: data.duration, distance: viewModel.distanceTrack) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
    }

    private var spoken: SpokenChart {
        SpokenChart(
            label: "Grade-adjusted \(title.lowercased()) over time",
            value: "Average \(gradeAdjusted.averageText(in: measure))" + viewModel.spokenDistance(in: system))
    }

    private struct SpokenChart: ViewModifier {
        let label: String
        let value: String

        func body(content: Content) -> some View {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label)
                .accessibilityValue(value)
        }
    }
}
