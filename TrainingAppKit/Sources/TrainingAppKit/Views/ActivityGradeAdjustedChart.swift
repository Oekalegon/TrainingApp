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

    private var title: String { measure.style == .pace ? "Pace" : "Speed" }

    var body: some View {
        let data = viewModel.chartData
        let domain = gradeAdjusted.plottedDomain(in: measure)
        VStack(alignment: .leading, spacing: 10) {
            // One column, not four: the figure is alone, and its label, written out as the splits card writes it, is too long
            // for a quarter of the card.
            ActivityFigureColumns(columns: 1) {
                ActivityFigure(
                    label: "Average Grade-Adjusted \(title)", value: gradeAdjusted.averageText(in: measure), font: .title3)
            }
            Chart {
                ActivityPaceLineMarks(points: gradeAdjusted.points, base: domain.lowerBound, measure: measure, tint: .cyan)
            }
            .chartXScale(domain: 0...max(data.duration, 1))
            .chartYScale(domain: domain)
            .chartXAxis { activityTimeAxis(duration: data.duration, distance: viewModel.distanceTrack) }
            .activityTimeAxisLine()
            .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
            .chartYAxis(.hidden)
            .activityChartSizing(height: 90)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Grade-adjusted \(title.lowercased()) over time")
            .accessibilityValue("Average \(gradeAdjusted.averageText(in: measure))" + viewModel.spokenDistance(in: system))
        }
        .padding(.vertical, 4)
    }
}
