import Foundation
import TrainingCore

/// The heart rate card and its detail screen (IOS-123): the activity's heart rate over time cut into runs of one
/// zone each, so the line can be drawn in that zone's colour, with the average and maximum.
///
/// The zones are the ones in effect when the activity started (`AthleteProfile.heartRateZoneModel(asOf:)`, IOS-122),
/// not today's, so an old activity keeps its colours when the athlete's zones change.
public struct ActivityHeartRate: Equatable, Sendable {
    /// One reading of the line.
    public struct Point: Equatable, Sendable {
        /// Seconds since the activity began.
        public let elapsed: TimeInterval
        /// Beats per minute.
        public let bpm: Double
        /// The zone the reading falls in: 0 below zone 1, 1...5, or `nil` when the athlete's zones can't say (no zone
        /// settings, or a threshold method without a threshold heart rate). Such a point is drawn in a neutral colour.
        public let zone: Int?
    }

    /// An unbroken stretch of the line in one zone. A reading alone between two pauses is a run of one point, which the
    /// chart draws as a dot. A run is a series of its own in the chart, so each can have its
    /// colour; `id` numbers them from 0.
    public struct Run: Identifiable, Equatable, Sendable {
        public let id: Int
        public let zone: Int?
        public let points: [Point]
    }

    /// The readings in order, one per point of the chart data (at most ``ActivityChartData/maximumPoints``).
    public let points: [Point]
    /// ``points`` cut where the zone changes or the recording paused. Where the zone changes the two runs share the
    /// reading at the change, so the line has no gap there.
    public let runs: [Run]
    /// The average heart rate in beats per minute, as the details grid shows it.
    public let averageBPM: Double?
    /// The maximum heart rate in beats per minute, as the details grid shows it (held for the sustained window).
    public let maximumBPM: Double?
    /// The activity's duration in seconds: the time axis runs from 0 to this.
    public let duration: TimeInterval
    /// The names of the sensors that measured it, the one with the most readings first; empty when none is known
    /// (IOS-151).
    public let sensorNames: [String]

    /// ``sensorNames`` as the card writes them ("COROS HR31, Apple Watch"); `nil` without any.
    public var sensorText: String? {
        sensorNames.isEmpty ? nil : sensorNames.joined(separator: ", ")
    }

    /// What VoiceOver reads for the sensors' line; `nil` without any.
    public var spokenSensorText: String? {
        sensorText.map { (sensorNames.count > 1 ? "Heart rate sensors, " : "Heart rate sensor, ") + $0 }
    }

    /// The heart rate of `activity` for its card, or `nil` when there is nothing to draw (fewer than two readings).
    ///
    /// - Parameters:
    ///   - activity: The completed activity; its start picks the zone settings.
    ///   - athlete: Supplies the zone settings in effect on `activity.start`.
    ///   - chartData: The activity's heart rate averaged down to a few hundred points, which this colours.
    ///   - averageBPM: The average heart rate to show.
    ///   - maximumBPM: The maximum heart rate to show.
    public static func make(
        activity: Activity, athlete: AthleteProfile, chartData: ActivityChartData,
        averageBPM: Double?, maximumBPM: Double?
    ) -> ActivityHeartRate? {
        let model = athlete.heartRateZoneModel(asOf: activity.start)
        // A reading that isn't a number can't be placed in a zone or on a chart.
        let readings = chartData.heartRate.filter { $0.value.isFinite }
        guard readings.count > 1 else { return nil }

        var points: [Point] = []
        var runs: [Run] = []
        var current: [Point] = []
        var currentSegment: Int?
        // The zone of the run being built: not its first point's, which on a zone change is the last reading of the
        // run before (shared so the colours meet).
        var currentZone: Int?
        func closeRun() {
            if current.count > 0 { runs.append(Run(id: runs.count, zone: currentZone, points: current)) }
            current = []
        }
        for reading in readings {
            let point = Point(elapsed: reading.elapsed, bpm: reading.value, zone: model?.zone(forBPM: reading.value))
            points.append(point)
            if let currentSegment, currentSegment != reading.segment {
                // A pause: the line breaks here, so the next run starts fresh.
                closeRun()
                currentZone = point.zone
            } else if let last = current.last, last.zone != point.zone {
                // The zone changes: the new run starts from the last reading so the colours meet.
                closeRun()
                current = [last]
                currentZone = point.zone
            } else if current.isEmpty {
                currentZone = point.zone
            }
            current.append(point)
            currentSegment = reading.segment
        }
        closeRun()
        return ActivityHeartRate(
            points: points, runs: runs, averageBPM: averageBPM, maximumBPM: maximumBPM, duration: chartData.duration,
            sensorNames: sensorNames(activity.heartRateSensors)
        )
    }

    /// The names of `sensors` in the order given, each once: the model, unless that only says "Watch", else the
    /// device's name, else the source's. A sensor without any of them is left out.
    static func sensorNames(_ sensors: [HeartRateSensor]?) -> [String] {
        var names: [String] = []
        for sensor in sensors ?? [] {
            let model = sensor.model == "Watch" ? nil : sensor.model
            if let name = model ?? sensor.name ?? sensor.sourceName, !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// The range the heart rate axis covers: the readings' range padded by 5 bpm and rounded outwards to a multiple of
    /// 10, so the gradient under the line has a baseline of its own. A flat recording still gets a range 10 bpm tall.
    public var yDomain: ClosedRange<Double> {
        let values = points.map(\.bpm)
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let lower = ((low - 5) / 10).rounded(.down) * 10
        let upper = max(((high + 5) / 10).rounded(.up) * 10, lower + 10)
        return lower...upper
    }

    /// The reading closest in time to `elapsed`, for the readout under a drag; `nil` without readings.
    public func nearestPoint(to elapsed: TimeInterval) -> Point? {
        points.min { abs($0.elapsed - elapsed) < abs($1.elapsed - elapsed) }
    }
}
