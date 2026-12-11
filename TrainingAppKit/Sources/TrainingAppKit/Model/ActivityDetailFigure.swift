import Foundation
import TrainingCore

/// One figure in the activity screen's details grid (IOS-118): a label over a value.
public struct ActivityDetailFigure: Identifiable, Equatable, Sendable {
    /// What the figure is. The grid shows them in the order ``ActivityDetailViewModel/figures(distanceSystem:)``
    /// gives.
    public enum Kind: Hashable, Sendable {
        case time
        case distance
        case pace
        case speed
        case load
        case averageHeartRate
        case maximumHeartRate
        case ascent
        case medianElevation
        case cadence
        case elapsedTime
        case perceivedEffort
    }

    public let kind: Kind
    public let label: String
    public let value: String
    /// Whether the value is an estimate (MVP2-8), which the grid marks.
    public var isEstimated = false
    /// The relative effort's number, which the grid shows in a circle before its word.
    public var effort: Int?

    public var id: Kind { kind }
}

extension ActivityDetailViewModel {
    /// The figures of the details grid (IOS-118), what belongs together side by side (decided 2026-12-09): time,
    /// distance and pace (per 100 m swimming, per 500 m rowing) or speed for cycling; then load, average and maximum
    /// heart rate and the relative effort; then ascent and median elevation, cadence, and the elapsed time when the activity stood still for
    /// a while. Load is near the top because it feeds the form graph. A figure without data is left out.
    ///
    /// - Parameters:
    ///   - sport: The sport the screen shows, which the athlete may have changed since it opened; the activity's own
    ///     when `nil`. It decides between pace and speed, and the cadence's unit.
    ///   - distanceSystem: Kilometres or miles; the caller's choice, so tests don't depend on the device.
    func figures(sport: Sport? = nil, distanceSystem: DistanceSystem = .deviceDefault) -> [ActivityDetailFigure] {
        let sport = sport ?? activity.sport
        var figures: [ActivityDetailFigure] = []
        let moving = summary.movingTime
        figures.append(.init(kind: .time, label: "Time", value: Self.timeText(moving)))
        let distance = summary.distanceMeters.flatMap { $0 > 0 ? $0 : nil }
        if let distance {
            figures.append(.init(
                kind: .distance, label: "Distance", value: WorkoutBlockCard.distanceText(distance, in: distanceSystem)))
        }
        // Not from a few metres of drift (a treadmill run with GPS on), which would give a pace of hours per km.
        if let distance, distance >= Self.minimumPaceDistance, moving > 0,
           let pace = paceFigure(sport: sport, meters: distance, seconds: moving, in: distanceSystem) {
            figures.append(pace)
        }
        if summary.load.confidence > 0 {
            figures.append(.init(kind: .load, label: "Load", value: loadText, isEstimated: isLoadEstimated))
        }
        if let average = summary.averageHeartRateBPM {
            figures.append(.init(kind: .averageHeartRate, label: "Avg Heart Rate", value: Self.bpmText(average)))
        }
        if let maximum = sustainedMaximumHeartRate {
            figures.append(.init(kind: .maximumHeartRate, label: "Max Heart Rate", value: Self.bpmText(maximum)))
        }
        if let effort = activity.perceivedExertion {
            figures.append(.init(kind: .perceivedEffort, label: "Relative Effort", value: RelativeEffort.text(effort), effort: effort))
        }
        if let gain = activity.elevation?.gainMeters, gain >= 1 {
            figures.append(.init(kind: .ascent, label: "Ascent", value: Self.heightText(gain, in: distanceSystem)))
        }
        if let median = elevation?.medianMeters {
            figures.append(.init(
                kind: .medianElevation, label: "Median Elevation", value: Self.heightText(median, in: distanceSystem)))
        }
        if let cadence = activity.cadence?.mean, cadence > 0, let unit = Self.cadenceUnit(sport) {
            figures.append(.init(kind: .cadence, label: "Avg Cadence", value: "\(Int(cadence.rounded())) \(unit)"))
        }
        // Only when it differs enough to say something: a pause, or a stop at a crossing or two.
        if activity.duration - moving >= 60 {
            figures.append(.init(kind: .elapsedTime, label: "Elapsed Time", value: Self.timeText(activity.duration)))
        }
        return figures
    }

    /// Pace, or speed for cycling, from the distance and the time moving.
    private func paceFigure(
        sport: Sport, meters: Double, seconds: Double, in system: DistanceSystem
    ) -> ActivityDetailFigure? {
        switch sport {
        case .running, .walking, .hiking:
            return .init(
                kind: .pace, label: "Avg Pace",
                value: WorkoutBlockCard.paceText(secondsPerKilometer: seconds / meters * 1000, in: system))
        case .cycling:
            let metersPerSecond = meters / seconds
            let value = system == .metric ? metersPerSecond * 3.6 : metersPerSecond * 3600 / 1609.344
            let unit = system == .metric ? "km/h" : "mph"
            return .init(
                kind: .speed, label: "Avg Speed", value: "\(value.formatted(.number.precision(.fractionLength(1)).locale(Self.numberLocale))) \(unit)")
        case .swimming:
            // Pools are measured in metres or yards, as the distance is.
            let length = system == .metric ? 100.0 : 91.44
            let unit = system == .metric ? "100 m" : "100 yd"
            return .init(kind: .pace, label: "Avg Pace", value: "\(Self.clockText(seconds / meters * length)) /\(unit)")
        case .rowing:
            return .init(kind: .pace, label: "Avg Pace", value: "\(Self.clockText(seconds / meters * 500)) /500 m")
        case .strength, .coreStrengthTraining, .other:
            return nil
        }
    }

    /// Steps or strokes per minute for the sports where the Watch counts them; revolutions for cycling.
    private static func cadenceUnit(_ sport: Sport) -> String? {
        switch sport {
        case .running, .walking, .hiking: "spm"
        case .cycling: "rpm"
        case .rowing: "spm"
        case .swimming, .strength, .coreStrengthTraining, .other: nil
        }
    }

    /// The shortest distance a pace is given for, in metres.
    static let minimumPaceDistance = 100.0

    /// The locale of the numbers, as ``WorkoutBlockCard/distanceText(_:in:)`` writes them: the distance system is the
    /// app's choice, not the device's.
    private static let numberLocale = Locale(identifier: "en_GB")

    /// "42:10", or "1:02:33" from an hour.
    static func timeText(_ seconds: Double) -> String {
        let whole = Duration.seconds(Int(seconds.rounded()))
        return seconds >= 3600
            ? whole.formatted(.time(pattern: .hourMinuteSecond))
            : whole.formatted(.time(pattern: .minuteSecond))
    }

    /// "2:05": minutes and seconds.
    private static func clockText(_ seconds: Double) -> String {
        Duration.seconds(Int(seconds.rounded())).formatted(.time(pattern: .minuteSecond))
    }

    private static func bpmText(_ bpm: Double) -> String {
        "\(Int(bpm.rounded())) bpm"
    }

    /// "124 m" or "407 ft": a climb or an altitude, in whole metres or feet.
    static func heightText(_ meters: Double, in system: DistanceSystem) -> String {
        system == .metric ? "\(Int(meters.rounded())) m" : "\(Int((meters / 0.3048).rounded())) ft"
    }
}
