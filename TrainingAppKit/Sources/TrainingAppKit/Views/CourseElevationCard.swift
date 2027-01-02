import Charts
import SwiftUI
import TrainingCore

/// The Elevation card of a planned workout or race with a course (IOS-157): the course's altitude against the distance,
/// its highest, median and lowest point, ascent and descent, average grade uphill and downhill, and its climbs, like a done workout's card
/// (``ActivityElevationCard``) but without times. Tapping it pushes ``CourseElevationDetailScreen`` (through `onSelect`).
public struct CourseElevationCard: View {
    let elevation: CourseElevation
    var system: DistanceSystem
    var onSelect: () -> Void
    @State private var highlightedClimb: Int?

    /// - Parameters:
    ///   - elevation: The course's elevation.
    ///   - system: The athlete's distance unit.
    ///   - onSelect: Opens the detail screen.
    public init(elevation: CourseElevation, system: DistanceSystem = .deviceDefault, onSelect: @escaping () -> Void) {
        self.elevation = elevation
        self.system = system
        self.onSelect = onSelect
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The table is outside the button: a tap on one of its rows highlights the climb on the chart.
            Button(action: onSelect) { summary }
                .buttonStyle(.plain)
                .accessibilityHint("Shows the elevation in large, with the course on a map")
            if !elevation.listedClimbs.isEmpty {
                ActivityClimbsTable(
                    climbs: elevation.climbs, descents: elevation.descents, system: system, measure: nil,
                    showsEffort: false, highlighted: $highlightedClimb)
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
            CourseGradeFigures(elevation: elevation)
            chart
        }
        .contentShape(Rectangle())
    }

    private func figure(_ label: String, _ meters: Double) -> some View {
        ActivityElevationFigure(label: label, meters: meters, system: system)
    }

    private var chart: some View {
        CourseElevationChart(elevation: elevation, system: system, highlightedClimb: highlightedClimb)
    }
}

/// The average grade uphill and downhill of a course (APP-85), under its ascent and descent.
struct CourseGradeFigures: View {
    let elevation: CourseElevation
    var font: Font = .title3

    var body: some View {
        ActivityFigureColumns(columns: 3) {
            ActivityFigure(label: "Avg Uphill", value: CourseElevation.gradeText(elevation.uphillGrade), font: font)
            ActivityFigure(label: "Avg Downhill", value: CourseElevation.gradeText(elevation.downhillGrade), font: font)
        }
    }
}

/// The course's altitude against the distance: the Elevation card's chart, and the profile pinned above the Mac's
/// workout info panel (MAC-112).
struct CourseElevationChart: View {
    let elevation: CourseElevation
    var system: DistanceSystem = .deviceDefault
    var highlightedClimb: Int?
    /// A stretch marked instead of a climb: what is picked in a tab of the Mac's info panel (MAC-112).
    var span: ClosedRange<Double>?
    var height: CGFloat = 90

    var body: some View {
        Chart {
            ActivityStretchMarks(span: span ?? elevation.span(ofClimb: highlightedClimb))
            CourseElevationLineMarks(elevation: elevation, system: system)
        }
        .chartXScale(domain: 0...max(elevation.distanceMeters, 1))
        .chartYScale(domain: elevation.yDomain(in: system))
        .courseDistanceAxis(system: system)
        .chartYAxis(.hidden)
        .activityChartSizing(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Elevation over the course")
        .accessibilityValue(elevation.spokenSummary(in: system) + elevation.spokenHighlight(ofClimb: highlightedClimb))
    }
}
