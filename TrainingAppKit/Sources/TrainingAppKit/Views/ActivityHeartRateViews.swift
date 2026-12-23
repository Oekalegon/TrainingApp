import Charts
import SwiftUI
import TrainingCore

extension ActivityHeartRate {
    /// The colour of a zone's part of the line: the zone's own, or a neutral grey below zone 1 and when the athlete's
    /// zones can't say.
    static func color(forZone zone: Int?) -> Color {
        zone.flatMap(HeartRateZone.init(rawValue:))?.color ?? .gray
    }

    /// "Zone 3 · Tempo", "Below Zone 1", or "No zones set" for a reading without a zone.
    static func zoneText(_ zone: Int?) -> String {
        guard let zone else { return "No zones set" }
        guard let known = HeartRateZone(rawValue: zone) else { return "Below Zone 1" }
        return "Zone \(zone) · \(known.displayName)"
    }

    /// "142 bpm", a heart rate as the details grid prints it.
    static func bpmText(_ bpm: Double) -> String {
        "\(Int(bpm.rounded())) bpm"
    }
}

/// The heart rate line, each run in its zone's colour. Shared by the card's small chart and the detail screen's large one.
struct ActivityHeartRateLineMarks: ChartContent {
    let heartRate: ActivityHeartRate
    var lineWidth: CGFloat = 1.5

    var body: some ChartContent {
        // Under each run a gradient from its zone's colour to clear, down to the axis's lower end. Drawn first so the
        // lines lie over it.
        ForEach(heartRate.runs.filter { $0.points.count > 1 }) { run in
            ForEach(Array(run.points.enumerated()), id: \.offset) { _, point in
                AreaMark(
                    x: .value("Time", point.elapsed), yStart: .value("Base", heartRate.yDomain.lowerBound),
                    yEnd: .value("Heart rate", point.bpm), series: .value("Fill", run.id)
                )
                .foregroundStyle(LinearGradient(
                    colors: [ActivityHeartRate.color(forZone: run.zone).opacity(0.45), ActivityHeartRate.color(forZone: run.zone).opacity(0)],
                    startPoint: .top, endPoint: .bottom))
            }
        }
        ForEach(heartRate.runs) { run in
            if run.points.count == 1, let point = run.points.first {
                // A line needs two points: a reading alone between two pauses is a dot.
                PointMark(x: .value("Time", point.elapsed), y: .value("Heart rate", point.bpm))
                    .symbolSize(12)
                    .foregroundStyle(ActivityHeartRate.color(forZone: run.zone))
            }
            ForEach(Array(run.points.enumerated()), id: \.offset) { _, point in
                LineMark(
                    x: .value("Time", point.elapsed), y: .value("Heart rate", point.bpm),
                    series: .value("Run", run.id)
                )
                .foregroundStyle(ActivityHeartRate.color(forZone: run.zone))
                .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
            }
        }
    }
}

/// The heart rate card of the activity screen (IOS-123): the line over time in zone colours, with the average and
/// maximum, and a line where each recorded step began. Under it the heart-rate histogram with the 80th percentile above
/// it, and the time in each zone as a table; at the bottom the sensors that measured it (IOS-151). Tapping it pushes ``ActivityHeartRateDetailScreen`` (through `onSelect`). The
/// card doesn't react to dragging (`docs/design/activity-sheet.md`, "Moving through the charts").
struct ActivityHeartRateCard: View {
    let viewModel: ActivityDetailViewModel
    let heartRate: ActivityHeartRate
    /// Called on a tap, to push ``ActivityHeartRateDetailScreen``. A button rather than a `NavigationLink`, which would
    /// add a disclosure chevron to the row.
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 10) {
                ActivityFigureColumns(columns: 2) { figures }
                chart
                histogram
                let zoneRows = viewModel.heartRateZoneRows
                if !zoneRows.isEmpty {
                    ActivityZonesTable(rows: zoneRows)
                }
                sensors
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows the heart rate in large, its histogram and time in zone")
    }

    private var chart: some View {
        Chart {
            ActivityStepMarks(steps: viewModel.chartData.steps, showsBands: false)
            ActivityHeartRateLineMarks(heartRate: heartRate)
        }
        .chartXScale(domain: 0...max(heartRate.duration, 1))
        .chartYScale(domain: heartRate.yDomain)
        .chartXAxis { activityTimeAxis(duration: heartRate.duration, distance: viewModel.distanceTrack) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: .deviceDefault))
        .chartYAxis(.hidden)
        .activityChartSizing(height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart rate over time")
        .accessibilityValue(ActivityHeartRateChart.spokenSummary(of: viewModel.chartData) + viewModel.spokenDistance())
    }

    /// What measured the heart rate (IOS-151), left out when unknown.
    @ViewBuilder
    private var sensors: some View {
        if let text = heartRate.sensorText, let spoken = heartRate.spokenSensorText {
            Label(text, systemImage: "sensor")
                .appFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken)
        }
    }

    @ViewBuilder
    private var figures: some View {
        figure("Average", heartRate.averageBPM)
        figure("Maximum", heartRate.maximumBPM)
    }

    /// Left out without any time in the zones, where the histogram would have nothing to draw. The 80th percentile is
    /// of the time in zones 1...5 only, while the table's shares count the time below zone 1 too.
    @ViewBuilder
    private var histogram: some View {
        if let percentile = viewModel.heartRateHistogram.percentileBPM(0.8) {
            ActivityFigureColumns(columns: 2) { figure("80th Percentile", percentile) }
                .padding(.top, 6)
            HeartRateHistogramChartView(
                histogram: viewModel.heartRateHistogram, showsCaption: false, horizontalPadding: 0, height: 130
            )
            .dynamicTypeSize(...ActivityTextSize.largest)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Heart rate histogram")
            .accessibilityValue("80th percentile \(ActivityHeartRate.bpmText(percentile))")
        }
    }

    @ViewBuilder
    private func figure(_ label: String, _ bpm: Double?) -> some View {
        if let bpm {
            ActivityHeartRateFigure(label: label, bpm: bpm, zone: viewModel.zoneValueText(bpm: bpm), font: .title3)
        }
    }
}

/// A heart rate and, as a figure of its own beside it, the zone it falls in.
struct ActivityHeartRateFigure: View {
    let label: String
    let bpm: Double
    /// "2.6" or "<1"; `nil` without zones, which leaves the zone out.
    let zone: String?
    let font: Font

    var body: some View {
        // Two of the card's four columns: the heart rate in one, its zone in the next.
        HStack(alignment: .bottom, spacing: ActivityFigureColumns<EmptyView>.spacing) {
            value("\(Int(bpm.rounded()))", label, unit: "bpm")
            value(zone ?? "", zone == nil ? "" : "Zone")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(spoken)
    }

    /// "144 bpm, zone 2.6", or "144 bpm, below zone 1".
    private var spoken: String {
        let heartRate = ActivityHeartRate.bpmText(bpm)
        guard let zone else { return heartRate }
        return heartRate + (zone == "<1" ? ", below zone 1" : ", zone \(zone)")
    }

    private func value(_ text: String, _ label: String, unit: String? = nil) -> some View {
        ActivityFigure(label: label, value: text, unit: unit, font: font)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The heart rate detail screen (IOS-123): the line large over the zone bands, the heart-rate histogram and the time in
/// each zone. Dragging along the line shows the same moment on the histogram: one moment shared by the screen's
/// charts (`docs/design/activity-sheet.md`, "Moving through the charts").
struct ActivityHeartRateDetailScreen: View {
    let viewModel: ActivityDetailViewModel
    /// The moment the athlete is dragging across, in seconds since the start; `nil` when they aren't.
    @State private var selectedElapsed: Double?

    private var heartRate: ActivityHeartRate? { viewModel.heartRate }
    private var selectedPoint: ActivityHeartRate.Point? {
        selectedElapsed.flatMap { heartRate?.nearestPoint(to: $0) }
    }

    var body: some View {
        List {
            if let heartRate {
                Section {
                    readout(for: selectedPoint, heartRate: heartRate)
                    largeChart(heartRate)
                }
                Section("Heart Rate Histogram") {
                    HeartRateHistogramChartView(
                        histogram: viewModel.heartRateHistogram, showsCaption: false, markerBPM: selectedPoint?.bpm, lineWidth: 2
                    )
                    .listRowInsets(EdgeInsets())
                    .padding(.vertical, 8)
                }
            }
            if viewModel.summary.timeInZone.total > 0 {
                timeInZoneSection
            }
        }
        .detailScreenTitle("Heart Rate")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// What is under the finger, or the average and maximum when nothing is.
    @ViewBuilder
    private func readout(for point: ActivityHeartRate.Point?, heartRate: ActivityHeartRate) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 16) {
            if let point {
                VStack(alignment: .leading, spacing: 0) {
                    Text(ActivityHeartRate.zoneText(point.zone)).appFont(.caption).foregroundStyle(.secondary)
                    Text(ActivityHeartRate.bpmText(point.bpm)).appFont(.title2.weight(.semibold)).monospacedDigit()
                }
                Spacer()
                Text(Duration.seconds(point.elapsed).formatted(.time(pattern: .hourMinuteSecond)))
                    .appFont(.callout).monospacedDigit().foregroundStyle(.secondary)
            } else {
                ActivityFigureColumns(columns: 2) { averageAndMaximum(heartRate) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func averageAndMaximum(_ heartRate: ActivityHeartRate) -> some View {
        ForEach([("Average", heartRate.averageBPM), ("Maximum", heartRate.maximumBPM)], id: \.0) { label, bpm in
            if let bpm {
                ActivityHeartRateFigure(label: label, bpm: bpm, zone: viewModel.zoneValueText(bpm: bpm), font: .title2)
            }
        }
    }

    private func largeChart(_ heartRate: ActivityHeartRate) -> some View {
        Chart {
            if let boundaries = viewModel.heartRateHistogram.zoneBoundariesBPM, boundaries.count == 6 {
                ForEach(HeartRateZone.allCases, id: \.self) { zone in
                    RectangleMark(
                        xStart: .value("Start", 0), xEnd: .value("End", max(heartRate.duration, 1)),
                        yStart: .value("Lower", boundaries[zone.rawValue - 1]),
                        yEnd: .value("Upper", boundaries[zone.rawValue])
                    )
                    .foregroundStyle(zone.color.opacity(0.12))
                }
            }
            ActivityStepMarks(steps: viewModel.chartData.steps, showsBands: false)
            ActivityHeartRateLineMarks(heartRate: heartRate, lineWidth: 2)
            if let selectedPoint {
                RuleMark(x: .value("Time", selectedPoint.elapsed))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Time", selectedPoint.elapsed), y: .value("Heart rate", selectedPoint.bpm))
                    .foregroundStyle(ActivityHeartRate.color(forZone: selectedPoint.zone))
            }
        }
        .chartXScale(domain: 0...max(heartRate.duration, 1))
        .chartYScale(domain: heartRate.yDomain)
        .chartXAxis { activityTimeAxis(duration: heartRate.duration, distance: viewModel.distanceTrack) }
        .activityTimeAxisLine()
        .activityDistanceRow(viewModel.distanceTicks(in: .deviceDefault))
        .chartYAxis { AxisMarks(position: .leading) }
        .chartXSelection(value: $selectedElapsed)
        .reportsPanelHover(selectedElapsed)
        .activityChartSizing(height: 240)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart rate over time")
        .accessibilityValue(ActivityHeartRateChart.spokenSummary(of: viewModel.chartData) + viewModel.spokenDistance())
    }

    /// Every zone 1...5, not just the ones the activity reached (MVP1-70), and the time below zone 1 as the card lists
    /// it, with the 80/20 split under them.
    private var timeInZoneSection: some View {
        Section {
            ForEach(viewModel.heartRateZoneRows) { row in
                LabeledContent {
                    Text(viewModel.zoneText(zone: row.id))
                } label: {
                    HStack(spacing: 8) {
                        Circle().fill(row.zone?.color ?? .gray).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(row.title)
                    }
                }
            }
        } header: {
            Text("Time in Zone")
        } footer: {
            Text(viewModel.polarizedText)
        }
    }
}
