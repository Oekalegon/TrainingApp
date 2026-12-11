import Charts
import GeoCore
import SwiftUI
import TrainingCore

/// The altitude line, filled under it in the colour of its grade zone, for the card's small chart and the detail screen's large one (IOS-130).
struct ActivityElevationLineMarks: ChartContent {
    let elevation: ActivityElevation
    let system: DistanceSystem
    var lineWidth: CGFloat = 1.5

    var body: some ChartContent {
        let base = elevation.yDomain(in: system).lowerBound
        // Under the line, the colour of the zone that piece is in: a series for each pair of readings, since a series
        // has one colour. Drawn first so the line lies over it.
        let pieces = zip(elevation.points, elevation.points.dropFirst()).enumerated()
            .filter { $0.element.0.segment == $0.element.1.segment }
        ForEach(Array(pieces), id: \.offset) { index, piece in
            if let color = ActivityGradeZone(grade: (piece.0.grade + piece.1.grade) / 2).color {
                ForEach([piece.0, piece.1], id: \.elapsed) { point in
                    AreaMark(
                        x: .value("Time", point.elapsed), yStart: .value("Base", base),
                        yEnd: .value("Elevation", ActivityElevation.plotted(point.meters, in: system)),
                        series: .value("Fill", "fill \(index)")
                    )
                    .foregroundStyle(LinearGradient(
                        colors: [color.opacity(0.45), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                }
            }
        }
        ForEach(Array(elevation.points.enumerated()), id: \.offset) { _, point in
            LineMark(
                x: .value("Time", point.elapsed),
                y: .value("Elevation", ActivityElevation.plotted(point.meters, in: system)),
                series: .value("Segment", point.segment)
            )
            .foregroundStyle(WorkoutColors.elevation)
            .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
        // A reading alone in its segment is a dot: a line needs two points.
        let counts = Dictionary(elevation.points.map { ($0.segment, 1) }, uniquingKeysWith: +)
        ForEach(elevation.points.filter { counts[$0.segment] == 1 }, id: \.elapsed) { point in
            PointMark(x: .value("Time", point.elapsed), y: .value("Elevation", ActivityElevation.plotted(point.meters, in: system)))
                .symbolSize(12)
                .foregroundStyle(WorkoutColors.elevation)
        }
    }
}

/// The climbs and then the descents, each hardest first: how long each was, what it gained or dropped, how steep it
/// was and the pace or speed it was run at.
private struct ActivityClimbsTable: View {
    let climbs: [ActivityClimb]
    let descents: [ActivityClimb]
    let system: DistanceSystem
    /// How the sport's pace or speed is written; `nil` for a sport with neither, which shows the time instead.
    let measure: ActivityPaceMeasure?
    /// The row highlighted on the chart above, counting through the climbs and then the descents.
    @Binding var highlighted: Int?

    var body: some View {
        ActivityTableSizing { table }
    }

    private var table: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
            if !climbs.isEmpty { rows(climbs, title: "Climb", height: "Ascent", from: 0) }
            if !descents.isEmpty {
                // Room between the two groups.
                if !climbs.isEmpty { Color.clear.frame(height: 6).gridCellUnsizedAxes(.horizontal) }
                rows(descents, title: "Downhill", height: "Descent", from: climbs.count)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A header row and a row for each of `items`, which are the rows from `first` on.
    @ViewBuilder
    private func rows(_ items: [ActivityClimb], title: String, height: String, from first: Int) -> some View {
        GridRow {
            Text(title).gridColumnAlignment(.leading)
            Text("Distance")
            Text(height)
            Text("Grade")
            Text(measure.map { $0.style == .pace ? "Pace" : "Speed" } ?? "Time")
        }
        .font(.caption).foregroundStyle(.secondary)
        ForEach(Array(items.enumerated()), id: \.offset) { index, climb in
            Divider()
            GridRow {
                // A modifier on a GridRow reaches every cell, so the row is read once, from its first cell.
                HStack(spacing: 8) {
                    Text("\(index + 1)").foregroundStyle(.secondary).fixedSize()
                    ActivityClimbShape(climb: climb, steepest: steepest)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(title) \(index + 1)")
                .accessibilityValue(spoken(climb))
                .highlightsStretchAccessibly(first + index, of: $highlighted)
                Group {
                    Text(length(climb)).foregroundStyle(WorkoutColors.distance)
                    Text(heightText(climb)).foregroundStyle(WorkoutColors.elevation)
                    Text(grade(climb)).foregroundStyle(ActivityGradeZone(grade: climb.grade).color ?? .primary)
                    Text(effortText(climb)).foregroundStyle(measure == nil ? WorkoutColors.duration : .blue)
                }
                .accessibilityHidden(true)
            }
            .font(.subheadline).monospacedDigit()
            .highlightsStretch(first + index, of: $highlighted)
        }
    }

    /// The steepest grade listed, which the slopes of the small profiles are drawn against.
    private var steepest: Double { (climbs + descents).map { abs($0.grade) }.max() ?? 0 }

    private func start(_ climb: ActivityClimb) -> String {
        ActivityDistanceTrack.axisText(meters: climb.startMeters, in: system)
    }

    /// Whole metres, to tens, under a kilometre.
    private func length(_ climb: ActivityClimb) -> String {
        system == .metric && climb.lengthMeters < 1000
            ? "\(Int((climb.lengthMeters / 10).rounded()) * 10) m"
            : ActivityDistanceTrack.axisText(meters: climb.lengthMeters, in: system)
    }

    private func heightText(_ climb: ActivityClimb) -> String {
        ActivityDetailViewModel.heightText(climb.heightMeters, in: system)
    }

    private func grade(_ climb: ActivityClimb) -> String {
        climb.grade.formatted(.percent.precision(.fractionLength(1)))
    }

    /// The pace or speed over the climb, without its pauses.
    private func effortText(_ climb: ActivityClimb) -> String {
        guard let measure else { return WorkoutBlockCard.durationText(climb.seconds) }
        guard climb.seconds > 0, climb.lengthMeters > 0 else { return "–" }
        return measure.text(measure.value(secondsPerKilometer: climb.seconds / climb.lengthMeters * 1000))
    }

    private func spoken(_ climb: ActivityClimb) -> String {
        "at \(start(climb)), \(length(climb)) long, \(heightText(climb)) \(climb.isDescent ? "descended" : "gained"), \(grade(climb)), \(measure == nil ? "in" : "at") \(effortText(climb))"
    }
}

/// A climb's profile in small, filled in the colours of its grade zones. All are as wide as each other and rise as far
/// as their average grade is of the steepest one's, so the steeper climb looks steeper however long it is.
private struct ActivityClimbShape: View {
    let climb: ActivityClimb
    let steepest: Double

    var body: some View {
        Canvas { context, size in
            let steps = climb.grades.count
            guard steps > 0, steepest > 0, climb.heightMeters > 0 else { return }
            let width = size.width / CGFloat(steps)
            // A foot of its own under the lowest point, so the start of a climb is seen too.
            func y(_ height: Double) -> CGFloat {
                size.height - 2 - CGFloat(max(height, 0) / climb.heightMeters * abs(climb.grade) / steepest) * (size.height - 3)
            }
            for step in 0..<steps {
                let left = CGFloat(step) * width, right = left + width
                var piece = Path()
                piece.move(to: CGPoint(x: left, y: size.height))
                piece.addLine(to: CGPoint(x: left, y: y(climb.heights[step])))
                piece.addLine(to: CGPoint(x: right, y: y(climb.heights[step + 1])))
                piece.addLine(to: CGPoint(x: right, y: size.height))
                piece.closeSubpath()
                // Faded to transparent from the piece's top, as the fill under the charts' lines.
                let color = ActivityGradeZone(grade: climb.grades[step]).color ?? .gray
                context.fill(piece, with: .linearGradient(
                    Gradient(colors: [color.opacity(0.45), color.opacity(0)]),
                    startPoint: CGPoint(x: left, y: min(y(climb.heights[step]), y(climb.heights[step + 1]))),
                    endPoint: CGPoint(x: left, y: size.height)))
            }
            var line = Path()
            line.addLines(climb.heights.enumerated().map { CGPoint(x: CGFloat($0.offset) * width, y: y($0.element)) })
            context.stroke(line, with: .color(WorkoutColors.elevation), lineWidth: 1)
        }
        .frame(width: 32, height: 14)
    }
}

/// The distance and time run in each grade zone, with the zone's colour and bounds.
private struct ActivityGradeZonesTable: View {
    let zones: [ActivityGradeZoneTotal]
    let system: DistanceSystem

    var body: some View {
        ActivityTableSizing { table }
    }

    private var table: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Zone").gridColumnAlignment(.leading)
                Text("Grade")
                Text("Distance")
                Text("Time")
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach(zones) { total in
                Divider()
                GridRow {
                    // A modifier on a GridRow reaches every cell, so the row is read once, from its first cell.
                    HStack(spacing: 6) {
                        Circle().fill(total.zone.color ?? .gray).frame(width: 8, height: 8)
                        Text(total.zone.name).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(total.zone.name), \(total.zone.rangeText)")
                    .accessibilityValue("\(distance(total)), \(WorkoutBlockCard.durationText(total.seconds))")
                    Group {
                        Text(total.zone.rangeText).foregroundStyle(.secondary)
                        Text(distance(total)).foregroundStyle(WorkoutColors.distance)
                        Text(WorkoutBlockCard.durationText(total.seconds)).foregroundStyle(WorkoutColors.duration)
                    }
                    .lineLimit(1)
                    .accessibilityHidden(true)
                }
                .font(.footnote).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func distance(_ total: ActivityGradeZoneTotal) -> String {
        ActivityDistanceTrack.axisText(meters: total.meters, in: system)
    }
}

/// A labelled elevation figure.
private struct ActivityElevationFigure: View {
    let label: String
    let meters: Double?
    let system: DistanceSystem
    var font: Font = .title3

    var body: some View {
        ActivityFigure(
            label: label, value: meters.map { ActivityDetailViewModel.heightText($0, in: system) } ?? "–", font: font)
    }
}

extension ActivityElevation {
    /// The rows of the table: the climbs, then the descents.
    var listedClimbs: [ActivityClimb] { climbs + descents }

    /// Where the row at `index` of the table lies on the time axis.
    func span(ofClimb index: Int?) -> ClosedRange<Double>? {
        index.flatMap { listedClimbs.indices.contains($0) ? listedClimbs[$0].span : nil }
    }

    /// "From 3 to 48 m, 120 m climbed".
    func spokenSummary(in system: DistanceSystem) -> String {
        let low = ActivityDetailViewModel.heightText(stats.minMeters, in: system)
        let high = ActivityDetailViewModel.heightText(stats.maxMeters, in: system)
        let gain = ActivityDetailViewModel.heightText(stats.gainMeters, in: system)
        return "From \(low) to \(high), \(gain) climbed"
    }
}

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
        .accessibilityValue(elevation.spokenSummary(in: system) + viewModel.spokenDistance(in: system))
    }
}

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
                        marker: marker)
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
                    Text("Hardest first. Each is at least \(Int(ActivityClimb.minimumLength)) m long with \(Int(ActivityClimb.minimumHeight)) m of height, on average \(ActivityClimb.minimumGrade.formatted(.percent)) or steeper up, \(ActivityClimb.minimumDescentGrade.formatted(.percent)) or steeper down.")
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
        .accessibilityValue(elevation.spokenSummary(in: system) + viewModel.spokenDistance(in: system))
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
