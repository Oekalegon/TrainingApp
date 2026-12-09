import Foundation
import TrainingCore

/// One figure in the activity screen's details grid (IOS-118): a label over a value.
public struct ActivityDetailFigure: Identifiable, Equatable, Sendable {
    /// What the figure is. The grid shows them in the order ``ActivityDetailViewModel/figures(distanceSystem:)``
    /// gives.
    public enum Kind: Hashable, Sendable {
        case time
        case distance
        case load
        case averageHeartRate
        case pace
        case speed
        case climb
        case maximumHeartRate
        case cadence
        case elapsedTime
        case perceivedEffort
    }

    public let kind: Kind
    public let label: String
    public let value: String
    /// Whether the value is an estimate (MVP2-8), which the grid marks.
    public var isEstimated = false

    public var id: Kind { kind }
}

extension ActivityDetailViewModel {
    /// The figures of the details grid (IOS-118). Time, distance, load and average heart rate come first, as the
    /// figures every endurance activity shares; load is among them because it feeds the form graph. Then the rest by
    /// sport: pace (per 100 m swimming, per 500 m rowing) or speed for cycling, climb, maximum heart rate, cadence,
    /// the elapsed time when the activity stood still for a while, and how hard it felt. A figure without data is left
    /// out.
    ///
    /// - Parameter distanceSystem: Kilometres or miles; the caller's choice, so tests don't depend on the device.
    func figures(distanceSystem: DistanceSystem = .deviceDefault) -> [ActivityDetailFigure] {
        var figures: [ActivityDetailFigure] = []
        let moving = summary.movingTime
        figures.append(.init(kind: .time, label: "Time", value: Self.timeText(moving)))
        let distance = summary.distanceMeters.flatMap { $0 > 0 ? $0 : nil }
        if let distance {
            figures.append(.init(
                kind: .distance, label: "Distance", value: WorkoutBlockCard.distanceText(distance, in: distanceSystem)))
        }
        if summary.load.confidence > 0 {
            figures.append(.init(kind: .load, label: "Load", value: loadText, isEstimated: isLoadEstimated))
        }
        if let average = summary.averageHeartRateBPM {
            figures.append(.init(kind: .averageHeartRate, label: "Avg Heart Rate", value: Self.bpmText(average)))
        }
        if let distance, moving > 0, let pace = paceFigure(meters: distance, seconds: moving, in: distanceSystem) {
            figures.append(pace)
        }
        if let gain = activity.elevation?.gainMeters, gain >= 1 {
            figures.append(.init(kind: .climb, label: "Climb", value: Self.climbText(gain, in: distanceSystem)))
        }
        if let maximum = activity.heartRate.map(\.bpm).max() {
            figures.append(.init(kind: .maximumHeartRate, label: "Max Heart Rate", value: Self.bpmText(maximum)))
        }
        if let cadence = activity.cadence?.mean, cadence > 0, let unit = cadenceUnit {
            figures.append(.init(kind: .cadence, label: "Avg Cadence", value: "\(Int(cadence.rounded())) \(unit)"))
        }
        // Only when it differs enough to say something: a pause, or a stop at a crossing or two.
        if activity.duration - moving >= 60 {
            figures.append(.init(kind: .elapsedTime, label: "Elapsed Time", value: Self.timeText(activity.duration)))
        }
        if let effort = activity.perceivedExertion {
            figures.append(.init(kind: .perceivedEffort, label: "Felt", value: "\(effort)/10"))
        }
        return figures
    }

    /// Pace, or speed for cycling, from the distance and the time moving.
    private func paceFigure(meters: Double, seconds: Double, in system: DistanceSystem) -> ActivityDetailFigure? {
        switch activity.sport {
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
    private var cadenceUnit: String? {
        switch activity.sport {
        case .running, .walking, .hiking: "spm"
        case .cycling: "rpm"
        case .rowing: "spm"
        case .swimming, .strength, .coreStrengthTraining, .other: nil
        }
    }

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

    private static func climbText(_ meters: Double, in system: DistanceSystem) -> String {
        system == .metric ? "\(Int(meters.rounded())) m" : "\(Int((meters / 0.3048).rounded())) ft"
    }
}
