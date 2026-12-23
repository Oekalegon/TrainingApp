import Charts
import SwiftUI
import TrainingCore

extension ActivityPower {
    /// The colour of a zone's part of the line (IOS-180): the power pink, stronger the harder the zone, from a faint
    /// shade for the easiest to the full pink for the hardest. One hue, so the power card stays apart from the heart
    /// rate's red-to-blue zones. Without a zone, the full pink.
    ///
    /// - Parameter zone: The zone from 1, or `nil` when the athlete has no zones for the sport.
    func color(forZone zone: Int?) -> Color {
        WorkoutColors.power.opacity(shade(forZone: zone))
    }

    /// The opacity of the power pink for a zone, from 0.3 for the easiest zone to 1 for the hardest; 1 without zones.
    func shade(forZone zone: Int?) -> Double {
        guard let zone, zoneCount > 1 else { return 1 }
        return 0.3 + 0.7 * Double(min(max(zone, 1), zoneCount) - 1) / Double(zoneCount - 1)
    }

    /// "Zone 3 · Threshold, 225 to 250 W", what VoiceOver hears for a row of the time in zone table.
    func spokenZone(_ row: ZoneRow) -> String {
        let range = switch (row.lowerWatts > 0, row.upperWatts) {
        case (true, let upper?): "\(Int(row.lowerWatts.rounded())) to \(Int(upper.rounded())) watts"
        case (false, let upper?): "under \(Int(upper.rounded())) watts"
        case (_, nil): "over \(Int(row.lowerWatts.rounded())) watts"
        }
        return "\(WorkoutBlockCard.durationText(row.seconds)), \(row.percentText), \(range)"
    }
}

/// The power line with a gradient under it, for the card's small chart and the detail screen's large one (IOS-131).
/// Each run in its zone's shade of pink (IOS-180); one colour when the athlete has no zones for the sport.
struct ActivityPowerLineMarks: ChartContent {
    let power: ActivityPower
    var lineWidth: CGFloat = 1.5

    var body: some ChartContent {
        // Under each run a gradient from its zone's shade to clear. Drawn first so the lines lie over it.
        ForEach(power.runs.filter { $0.points.count > 1 }) { run in
            ForEach(Array(run.points.enumerated()), id: \.offset) { _, point in
                AreaMark(
                    x: .value("Time", point.elapsed), yStart: .value("Base", power.yDomain.lowerBound),
                    yEnd: .value("Power", point.watts), series: .value("Fill", run.id)
                )
                .foregroundStyle(LinearGradient(
                    colors: [power.color(forZone: run.zone).opacity(0.4), power.color(forZone: run.zone).opacity(0)],
                    startPoint: .top, endPoint: .bottom))
            }
        }
        ForEach(power.runs) { run in
            // A reading alone in its segment is a dot: a line needs two points.
            if run.points.count == 1, let point = run.points.first {
                PointMark(x: .value("Time", point.elapsed), y: .value("Power", point.watts))
                    .symbolSize(12)
                    .foregroundStyle(power.color(forZone: run.zone))
            }
            ForEach(Array(run.points.enumerated()), id: \.offset) { _, point in
                LineMark(x: .value("Time", point.elapsed), y: .value("Power", point.watts), series: .value("Run", run.id))
                    .foregroundStyle(power.color(forZone: run.zone))
                    .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
            }
        }
    }
}

/// The time in each power zone as a table under the histogram (IOS-180): a row per zone with its watt range, the time
/// in it and its share, in the manner of ``ActivityZonesTable``. The zone's dot has the zone's shade of pink.
struct ActivityPowerZonesTable: View {
    let power: ActivityPower

    /// The range is left out where the table with it doesn't fit, as in ``ActivityZonesTable``.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            table(showsRange: true)
            ActivityTableSizing { table(showsRange: false) }
        }
        .dynamicTypeSize(...ActivityTextSize.largest)
    }

    private func table(showsRange: Bool) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Zone").gridColumnAlignment(.leading)
                if showsRange { Text("Range") }
                Text("Time")
                Text("Share")
            }
            .appFont(.caption).foregroundStyle(.secondary)
            ForEach(power.zoneRows) { row in
                Divider()
                GridRow {
                    HStack(spacing: 6) {
                        Circle().fill(power.color(forZone: row.number)).frame(width: 8, height: 8)
                        Text("\(row.number) · \(row.name)").lineLimit(1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Zone \(row.number), \(row.name)")
                    .accessibilityValue(power.spokenZone(row))
                    Group {
                        if showsRange { ActivityFigure.textWithSmallUnit(row.rangeText, unitWeight: .regular).foregroundStyle(.secondary) }
                        Text(WorkoutBlockCard.durationText(row.seconds)).foregroundStyle(WorkoutColors.duration)
                        Text(row.percentText)
                    }
                    .accessibilityHidden(true)
                }
                .lineLimit(1)
                .appFont(.subheadline).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The average, maximum and normalized power, as the card and the detail screen show them.
struct ActivityPowerFigures: View {
    let power: ActivityPower
    var font: Font = .title3

    var body: some View {
        figure("Average", power.stats.averageWatts)
        figure("Maximum", power.stats.maximumWatts)
        if let normalized = power.stats.normalizedWatts {
            figure("Normalized", normalized)
        }
    }

    private func figure(_ label: String, _ watts: Double) -> some View {
        ActivityFigure(label: label, value: ActivityPower.wattsNumber(watts), unit: "W", font: font)
    }
}

/// How long was spent at each power: a continuous line like the pace histogram. With zones, each zone has a faint band
/// behind the chart and its shade of pink under the line, like the heart rate histogram; the times are in the table
/// under it (IOS-131, IOS-180).
struct ActivityPowerHistogramChart: View {
    let power: ActivityPower
    /// The power under the finger on the line chart, marked with a dashed line; `nil` when nothing is.
    var markerWatts: Double? = nil
    var height: CGFloat = 130

    var body: some View {
        let spans = power.histogramZoneSpans
        return Chart {
            if let markerWatts, power.histogramDomain.contains(markerWatts) {
                RuleMark(x: .value("Selected", markerWatts))
                    .foregroundStyle(Color.primary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            ForEach(spans) { span in
                RectangleMark(xStart: .value("Lower", span.lower), xEnd: .value("Upper", span.upper))
                    .foregroundStyle(WorkoutColors.power.opacity(0.04 + 0.14 * power.shade(forZone: span.zone)))
            }
            // Under the line a gradient from the zone's shade to clear: the whole curve cut to each zone, so the shade
            // changes at the zone's boundary and not at the nearest bin.
            ForEach(spans) { span in
                ForEach(power.bins, id: \.watts) { bin in
                    AreaMark(
                        x: .value("Power", bin.watts + power.binWatts / 2), yStart: .value("Base", 0.0),
                        yEnd: .value("Minutes", bin.minutes), series: .value("Fill", span.id))
                        .foregroundStyle(LinearGradient(
                            colors: [WorkoutColors.power.opacity(0.7 * power.shade(forZone: span.zone)), WorkoutColors.power.opacity(0)],
                            startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                }
                .mask {
                    RectangleMark(xStart: .value("Lower", span.lower), xEnd: .value("Upper", span.upper))
                }
            }
            // A thin pink line up from the axis to the curve at each boundary between two zones.
            ForEach(spans.dropFirst()) { span in
                RuleMark(x: .value("Zone start", span.lower), yStart: .value("Base", 0.0),
                         yEnd: .value("Minutes", power.histogramMinutes(at: span.lower)))
                    .foregroundStyle(WorkoutColors.power.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(power.bins, id: \.watts) { bin in
                LineMark(x: .value("Power", bin.watts + power.binWatts / 2), y: .value("Minutes", bin.minutes))
                    .foregroundStyle(WorkoutColors.power)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                    .interpolationMethod(.monotone)
            }
        }
        .chartXScale(domain: power.histogramDomain)
        .chartXAxis {
            let ticks = ActivityChartData.niceTicks(in: power.histogramDomain, steps: [25, 50, 100, 200], maximumCount: 6)
            AxisMarks(values: ticks) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let watts = value.as(Double.self) { Text(ActivityPower.wattsText(watts)) }
                }
            }
        }
        .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine() } }
        .frame(height: height)
        .dynamicTypeSize(...ActivityTextSize.largest)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power histogram")
        .accessibilityValue(power.spokenHistogram(marking: markerWatts))
    }
}

/// The power card of the activity screen (IOS-131), built like the heart rate card: the average, maximum (held 10 s)
/// and normalized power, the line over time with a line where each recorded step began, and the histogram under it.
/// Tapping it pushes ``ActivityPowerDetailScreen`` (through `onSelect`); it doesn't react to dragging.
struct ActivityPowerCard: View {
    let viewModel: ActivityDetailViewModel
    let power: ActivityPower
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                ActivityFigureColumns(columns: 3) { ActivityPowerFigures(power: power) }
                if let caption = power.perKilogramCaption {
                    Text(caption).appFont(.footnote).foregroundStyle(.secondary)
                        .accessibilityLabel(power.spokenPerKilogramCaption ?? caption)
                }
                chart
                ActivityPowerHistogramChart(power: power)
                    .padding(.top, 6)
                if !power.zoneRows.isEmpty { ActivityPowerZonesTable(power: power) }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the power in large and its histogram")
    }

    private var chart: some View {
        Chart {
            ActivityStepMarks(steps: viewModel.chartData.steps, showsBands: false)
            ActivityPowerLineMarks(power: power)
        }
        .chartXScale(domain: 0...max(power.duration, 1))
        .chartYScale(domain: power.yDomain)
        .chartXAxis { activityTimeAxis(duration: power.duration, distance: viewModel.distanceTrack) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: .deviceDefault))
        .chartYAxis(.hidden)
        .activityChartSizing(height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power over time")
        .accessibilityValue(power.spokenSummary + viewModel.spokenDistance())
    }
}

/// The power detail screen (IOS-131): the line large and the histogram. Dragging along the line shows the same power
/// on the histogram, one moment shared by the screen's charts (`docs/design/activity-sheet.md`, "Moving through the
/// charts"). The Mac shows it as the info panel's Power tab.
struct ActivityPowerDetailScreen: View {
    let viewModel: ActivityDetailViewModel
    /// The moment the athlete is dragging across, in seconds since the start; `nil` when they aren't.
    @State private var selectedElapsed: Double?

    private var power: ActivityPower? { viewModel.power }
    private var selectedPoint: ActivityPower.Point? {
        selectedElapsed.flatMap { power?.nearestPoint(to: $0) }
    }

    var body: some View {
        List {
            if let power {
                Section {
                    readout(power)
                    largeChart(power)
                }
                Section("Power Histogram") {
                    ActivityPowerHistogramChart(power: power, markerWatts: selectedPoint?.watts, height: 172)
                        .padding(.vertical, 8)
                }
                if !power.zoneRows.isEmpty {
                    Section("Time in Zone") { ActivityPowerZonesTable(power: power).padding(.vertical, 4) }
                }
                if let average = power.averageWattsPerKilogram, let mass = power.bodyMassKilograms {
                    Section {
                        LabeledContent("Average", value: ActivityPower.wattsPerKilogramText(average))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Average")
                            .accessibilityValue(ActivityPower.spokenWattsPerKilogram(average))
                        if let normalized = power.normalizedWattsPerKilogram {
                            LabeledContent("Normalized", value: ActivityPower.wattsPerKilogramText(normalized))
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("Normalized")
                                .accessibilityValue(ActivityPower.spokenWattsPerKilogram(normalized))
                        }
                        LabeledContent("Body Mass", value: "\(mass.formatted(.number.precision(.fractionLength(0...1)))) kg")
                    } header: {
                        Text("Watts per Kilogram")
                    } footer: {
                        Text("Your body mass from Apple Health on the day of the activity.")
                    }
                }
                if let decoupling = power.decoupling, let text = power.decouplingText {
                    Section {
                        LabeledContent("Decoupling", value: text)
                        LabeledContent("First Half", value: Self.efficiencyText(decoupling.firstHalfEfficiency))
                        LabeledContent("Second Half", value: Self.efficiencyText(decoupling.secondHalfEfficiency))
                    } header: {
                        Text("Heart Rate Drift")
                    } footer: {
                        Text((power.decouplingMeaning ?? "") + " It only means something on a steady run, and leaves out the first 10 minutes.")
                    }
                }
            }
        }
        .detailScreenTitle("Power")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// A half's efficiency, in watts for each beat a minute.
    private static func efficiencyText(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(2)))) W/bpm"
    }

    /// What is under the finger, or the figures when nothing is.
    @ViewBuilder
    private func readout(_ power: ActivityPower) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 16) {
            if let point = selectedPoint {
                ActivityFigure(label: "Power", value: ActivityPower.wattsNumber(point.watts), unit: "W", font: .title2)
                Spacer()
                Text(Duration.seconds(point.elapsed).formatted(.time(pattern: .hourMinuteSecond)))
                    .appFont(.callout).monospacedDigit().foregroundStyle(.secondary)
            } else {
                ActivityFigureColumns(columns: 3) { ActivityPowerFigures(power: power, font: .title2) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func largeChart(_ power: ActivityPower) -> some View {
        Chart {
            ActivityStepMarks(steps: viewModel.chartData.steps, showsBands: false)
            ActivityPowerLineMarks(power: power, lineWidth: 2)
            if let selectedPoint {
                RuleMark(x: .value("Time", selectedPoint.elapsed))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Time", selectedPoint.elapsed), y: .value("Power", selectedPoint.watts))
                    .foregroundStyle(power.color(forZone: selectedPoint.zone))
            }
        }
        .chartXScale(domain: 0...max(power.duration, 1))
        .chartYScale(domain: power.yDomain)
        .chartXAxis { activityTimeAxis(duration: power.duration, distance: viewModel.distanceTrack) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: .deviceDefault))
        .chartYAxis { AxisMarks(position: .leading) }
        .chartXSelection(value: $selectedElapsed)
        .reportsPanelHover(selectedElapsed)
        .activityChartSizing(height: 240)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Power over time")
        .accessibilityValue(power.spokenSummary + viewModel.spokenDistance())
    }
}
