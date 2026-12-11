import Charts
import GeoCore
import SwiftUI
import TrainingCore

/// The elevation detail screen (IOS-130): the altitude large, the route on a map with a marker that follows the finger
/// on the chart, and the route's figures beside the Watch's own.
struct ActivityElevationDetailScreen: View {
    let viewModel: ActivityDetailViewModel
    let elevation: ActivityElevation
    var system: DistanceSystem = .deviceDefault
    private let measure: ActivityPaceMeasure?
    /// A map of its own, so that its size doesn't move the header's; `nil` without a route.
    @State private var map: RouteMapViewModel?
    private let positions: ActivityRoutePositions?
    /// The moment under the finger, in seconds since the start.
    @State private var selectedElapsed: Double?
    @State private var highlightedClimb: Int?

    init(
        viewModel: ActivityDetailViewModel, elevation: ActivityElevation, routeMap: RouteMapViewModel?,
        system: DistanceSystem = .deviceDefault, measure: ActivityPaceMeasure? = nil
    ) {
        self.viewModel = viewModel
        self.elevation = elevation
        self.system = system
        self.measure = measure
        self.positions = routeMap.map { ActivityRoutePositions(route: $0.route) }
        _map = State(initialValue: routeMap.map {
            RouteMapViewModel(route: $0.route, library: $0.library, supply: $0.supply)
        })
    }

    private var selectedPoint: ActivityElevation.Point? { selectedElapsed.flatMap { elevation.point(at: $0) } }

    /// Where the finger's moment was; `nil` in a pause or without a position.
    private var marker: Coordinate? {
        selectedElapsed.flatMap { elapsed in
            positions?.coordinate(at: viewModel.activity.start.addingTimeInterval(elapsed))
        }
    }

    var body: some View {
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
                        // A drag on it scrolls the screen; the full map is a tap on the activity's header.
                        .allowsHitTesting(false)
                        .listRowInsets(EdgeInsets())
                }
            }
            if !elevation.listedClimbs.isEmpty {
                Section {
                    ActivityClimbsTable(
                        climbs: elevation.climbs, descents: elevation.descents, system: system, measure: measure,
                        highlighted: $highlightedClimb)
                } header: {
                    Text("Climbs and Descents")
                } footer: {
                    Text("Hardest first. Each is at least \(ActivityDetailViewModel.heightText(ActivityClimb.minimumLength, in: system)) long with \(ActivityDetailViewModel.heightText(ActivityClimb.minimumHeight, in: system)) of height, on average \(ActivityClimb.minimumGrade.formatted(.percent)) or steeper up, \(ActivityClimb.minimumDescentGrade.formatted(.percent)) or steeper down.")
                }
            }
            if !elevation.zones.isEmpty {
                Section("Grade Zones") {
                    ActivityGradeZonesTable(zones: elevation.zones, system: system)
                }
            }
            if let recorded = elevation.recorded {
                watchSection(recorded)
            }
        }
        .navigationTitle("Elevation")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// What is under the finger, or the route's figures when nothing is.
    private var readout: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let selectedElapsed {
                HStack(alignment: .lastTextBaseline) {
                    ActivityElevationFigure(label: "Elevation", meters: selectedPoint?.meters, system: system, font: .title2)
                    Spacer()
                    Text(Duration.seconds(selectedElapsed).formatted(.time(pattern: .hourMinuteSecond)))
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
            ActivityStepMarks(steps: viewModel.chartData.steps, showsBands: false)
            ActivityElevationLineMarks(elevation: elevation, system: system, lineWidth: 2)
            if let selectedPoint {
                RuleMark(x: .value("Time", selectedPoint.elapsed))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(
                    x: .value("Time", selectedPoint.elapsed),
                    y: .value("Elevation", ActivityElevation.plotted(selectedPoint.meters, in: system))
                )
                .foregroundStyle(WorkoutColors.elevation)
            }
        }
        .chartXScale(domain: 0...max(elevation.duration, 1))
        .chartYScale(domain: elevation.yDomain(in: system))
        .chartXAxis { activityTimeAxis(duration: elevation.duration, distance: viewModel.distanceTrack, system: system) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: system), system: system)
        .chartYAxis { AxisMarks(position: .leading) }
        .chartXSelection(value: $selectedElapsed)
        .activityChartSizing(height: 190)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Elevation over time")
        .accessibilityValue(
            elevation.spokenSummary(in: system) + viewModel.spokenDistance(in: system)
                + elevation.spokenHighlight(ofClimb: highlightedClimb))
    }

    private func watchSection(_ recorded: RecordedElevation) -> some View {
        Section {
            ActivityFigureColumns(columns: 3) {
                ActivityElevationFigure(label: "Watch Ascent", meters: recorded.gainMeters, system: system)
                ActivityElevationFigure(label: "Watch Descent", meters: recorded.lossMeters, system: system)
            }
        } header: {
            Text("Recorded by the Watch")
        } footer: {
            Text("The figures above come from the route. The Watch measures its own with its barometer, which can be off when clothing covers it.")
        }
    }
}
