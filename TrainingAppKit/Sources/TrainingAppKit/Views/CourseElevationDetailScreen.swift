import Charts
import GeoCore
import SwiftUI
import TrainingCore

/// The elevation of a course large (IOS-157): the altitude against the distance, the course on a map with a marker that
/// follows the finger on the chart, its climbs and descents, and the distance in each grade zone. Like a done workout's
/// screen (``ActivityElevationDetailScreen``) but without times.
public struct CourseElevationDetailScreen: View {
    let elevation: CourseElevation
    var system: DistanceSystem
    /// A map of its own; `nil` without one.
    @State private var map: RouteMapViewModel?
    /// The distance under the finger, in metres along the course.
    @State private var selectedDistance: Double?
    @State private var highlightedClimb: Int?

    /// - Parameters:
    ///   - elevation: The course's elevation.
    ///   - routeMap: A map of the course (``CourseRouteLine``), copied so this screen's map has a size of its own;
    ///     `nil` for none.
    ///   - system: The athlete's distance unit.
    public init(elevation: CourseElevation, routeMap: RouteMapViewModel?, system: DistanceSystem = .deviceDefault) {
        self.elevation = elevation
        self.system = system
        _map = State(initialValue: routeMap.map {
            RouteMapViewModel(route: $0.route, library: $0.library, supply: $0.supply)
        })
    }

    private var selectedPoint: CourseElevation.Point? { selectedDistance.flatMap { elevation.point(atDistance: $0) } }

    /// Where the finger's distance is on the map. The map's route measures its length a little differently, so the
    /// distance is taken as a share of the course.
    private var marker: Coordinate? {
        guard let selectedDistance, let route = map?.route, elevation.distanceMeters > 0 else { return nil }
        return route.coordinate(atDistance: selectedDistance / elevation.distanceMeters * route.length)
    }

    public var body: some View {
        List {
            Section {
                readout
                chart
            }
            if let map {
                Section {
                    RouteMapView(
                        viewModel: map, topInset: 0, bottomInset: 0, showsCredit: true, sketchesWithoutMap: true,
                        marker: marker, showsLabels: false)
                        .frame(height: 220)
                        // A drag on it scrolls the screen.
                        .allowsHitTesting(false)
                        .listRowInsets(EdgeInsets())
                }
            }
            if !elevation.listedClimbs.isEmpty {
                Section {
                    ActivityClimbsTable(
                        climbs: elevation.climbs, descents: elevation.descents, system: system, measure: nil,
                        showsEffort: false, highlighted: $highlightedClimb)
                } header: {
                    Text("Climbs and Descents")
                } footer: {
                    Text("Hardest first. Each is at least \(ActivityDetailViewModel.heightText(ActivityClimb.minimumLength, in: system)) long with \(ActivityDetailViewModel.heightText(ActivityClimb.minimumHeight, in: system)) of height, on average \(ActivityClimb.minimumGrade.formatted(.percent)) or steeper up, \(ActivityClimb.minimumDescentGrade.formatted(.percent)) or steeper down.")
                }
            }
            if !elevation.zones.isEmpty {
                Section("Grade Zones") {
                    ActivityGradeZonesTable(zones: elevation.zones, system: system, showsTime: false)
                }
            }
        }
        .navigationTitle("Elevation")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// What is under the finger, or the course's figures when nothing is.
    private var readout: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let selectedDistance {
                HStack(alignment: .lastTextBaseline) {
                    ActivityElevationFigure(label: "Elevation", meters: selectedPoint?.meters, system: system, font: .title2)
                    Spacer()
                    Text(ActivityDistanceTrack.axisText(meters: selectedDistance, in: system))
                        .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                }
                // The second row of the figures it replaces, so the chart under it doesn't move.
                ActivityElevationFigure(label: " ", meters: nil, system: system, font: .title2).hidden()
            } else {
                ActivityFigureColumns(columns: 3) {
                    ActivityElevationFigure(label: "Min", meters: elevation.stats.minMeters, system: system, font: .title2)
                    ActivityElevationFigure(label: "Median", meters: elevation.medianMeters, system: system, font: .title2)
                    ActivityElevationFigure(label: "Max", meters: elevation.stats.maxMeters, system: system, font: .title2)
                }
                ActivityFigureColumns(columns: 3) {
                    ActivityElevationFigure(label: "Ascent", meters: elevation.stats.gainMeters, system: system, font: .title2)
                    ActivityElevationFigure(label: "Descent", meters: elevation.stats.lossMeters, system: system, font: .title2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var chart: some View {
        Chart {
            ActivityStretchMarks(span: elevation.span(ofClimb: highlightedClimb))
            CourseElevationLineMarks(elevation: elevation, system: system, lineWidth: 2)
            if let selectedPoint {
                RuleMark(x: .value("Distance", selectedPoint.distance))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(
                    x: .value("Distance", selectedPoint.distance),
                    y: .value("Elevation", ActivityElevation.plotted(selectedPoint.meters, in: system))
                )
                .foregroundStyle(WorkoutColors.elevation)
            }
        }
        .chartXScale(domain: 0...max(elevation.distanceMeters, 1))
        .chartYScale(domain: elevation.yDomain(in: system))
        .courseDistanceAxis(system: system, count: 5)
        .chartYAxis { AxisMarks(position: .leading) }
        .chartXSelection(value: $selectedDistance)
        .activityChartSizing(height: 190)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Elevation over the course")
        .accessibilityValue(elevation.spokenSummary(in: system) + elevation.spokenHighlight(ofClimb: highlightedClimb))
    }
}
