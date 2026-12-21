import Charts
import SwiftUI
import TrainingCore

/// "Other Times" on the planned workout view (IOS-134): the grade-adjusted pace and the average power of each time the
/// athlete did this workout's template with similar settings, a point on the day it was done. Points only, not a line,
/// since the runs are days or weeks apart and differ a little in their settings; the run of the plan being shown, when it
/// is done, is larger and outlined. Faster is higher on the pace graph, as on the other pace graphs.
struct TemplateProgressChartsCard: View {
    let charts: TemplateProgressCharts

    var body: some View {
        if let measure = charts.measure, !charts.pace.isEmpty, let summary = charts.paceSummary {
            let plotted = charts.plottedPace
            graph(
                title: "Grade-Adjusted Pace", points: plotted, color: .blue, summary: summary,
                domain: PowerProgressViewModel.domain(plotted.map { PowerProgressViewModel.Point(date: $0.date, value: $0.value) }),
                axis: { Text(measure.figureText(-$0)) })
        }
        if !charts.power.isEmpty, let summary = charts.powerSummary {
            graph(
                title: "Average Power", points: charts.power, color: WorkoutColors.power, summary: summary,
                domain: PowerProgressViewModel.domain(charts.power.map { PowerProgressViewModel.Point(date: $0.date, value: $0.value) }),
                axis: { Text("\(Int($0.rounded()))") })
        }
    }

    private func graph<Axis: View>(
        title: String, points: [TemplateProgressCharts.Point], color: Color, summary: String,
        domain: ClosedRange<Double>, @ViewBuilder axis: @escaping (Double) -> Axis
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            Chart(points) { point in
                PointMark(x: .value("Date", point.date), y: .value(title, point.value))
                    .foregroundStyle(color)
                    .symbolSize(point.isThisRun ? 90 : 36)
                if point.isThisRun {
                    PointMark(x: .value("Date", point.date), y: .value(title, point.value))
                        .foregroundStyle(.clear)
                        .symbol { Circle().strokeBorder(Color.primary, lineWidth: 1.5).frame(width: 12, height: 12) }
                }
            }
            .chartYScale(domain: domain)
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel { if let number = value.as(Double.self) { axis(number) } }
                }
            }
            .frame(height: 140)
            .accessibilityElement()
            .accessibilityLabel(summary)
        }
        .padding(.vertical, 6)
    }
}
