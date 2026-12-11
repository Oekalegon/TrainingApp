import Charts
import SwiftUI
import TrainingCore

/// The elevation card of the activity screen (IOS-130): the altitude over time with the climb and descent, and the
/// highest, median and lowest altitude and the climbs, all from the route. Tapping it pushes ``ActivityElevationDetailScreen`` (through
/// `onSelect`). Like the other cards it doesn't react to dragging.
struct ActivityElevationCard: View {
    let viewModel: ActivityDetailViewModel
    let elevation: ActivityElevation
    var system: DistanceSystem = .deviceDefault
    var measure: ActivityPaceMeasure? = nil
    var onSelect: () -> Void
    @State private var highlightedClimb: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The table is outside the button: a tap on one of its rows highlights the climb on the chart.
            Button(action: onSelect) { summary }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the elevation in large, with the route on a map")
            if !elevation.listedClimbs.isEmpty {
                ActivityClimbsTable(
                    climbs: elevation.climbs, descents: elevation.descents, system: system, measure: measure,
                    highlighted: $highlightedClimb)
            }
        }
        .padding(.vertical, 4)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 10) {
            ActivityFigureColumns(columns: 3) {
                figure("Max Elevation", elevation.stats.maxMeters)
                figure("Median Elevation", elevation.medianMeters)
                figure("Min Elevation", elevation.stats.minMeters)
            }
            ActivityFigureColumns(columns: 3) {
                figure("Ascent", elevation.stats.gainMeters)
                figure("Descent", elevation.stats.lossMeters)
            }
            chart
        }
        .contentShape(Rectangle())
    }

    private func figure(_ label: String, _ meters: Double) -> some View {
        ActivityElevationFigure(label: label, meters: meters, system: system)
    }

    private var chart: some View {
        Chart {
            ActivityStretchMarks(span: elevation.span(ofClimb: highlightedClimb))
            ActivityStepMarks(steps: viewModel.chartData.steps, showsBands: false)
            ActivityElevationLineMarks(elevation: elevation, system: system)
        }
        .chartXScale(domain: 0...max(elevation.duration, 1))
        .chartYScale(domain: elevation.yDomain(in: system))
        .chartXAxis { activityTimeAxis(duration: elevation.duration, distance: viewModel.distanceTrack, system: system) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
        .chartYAxis(.hidden)
        .activityChartSizing(height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Elevation over time")
        .accessibilityValue(
            elevation.spokenSummary(in: system) + viewModel.spokenDistance(in: system)
                + elevation.spokenHighlight(ofClimb: highlightedClimb))
    }
}
