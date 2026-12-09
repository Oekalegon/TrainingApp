import Foundation
import TrainingCore

/// How the pace card and its detail screen (IOS-124) measure and write the speed of an activity: pace per kilometre or
/// mile for running, walking and hiking, per 100 m (or yards) for swimming, per 500 m for rowing, and speed for cycling.
/// The chart data holds seconds per kilometre whatever the sport; this turns that into the figure the athlete reads.
public struct ActivityPaceMeasure: Equatable, Sendable {
    /// What is written: a time per distance, or a distance per hour.
    public enum Style: Equatable, Sendable {
        /// Seconds taken to cover ``ActivityPaceMeasure/unitMeters``; smaller is faster.
        case pace
        /// Kilometres (or miles) an hour; larger is faster.
        case speed
    }

    public let style: Style
    /// The distance a pace is for, in metres: 1000 for a kilometre, 1609.344 for a mile, 100 or 91.44 for swimming,
    /// 500 for rowing. It is also the length of a split; for cycling, which shows speed, a kilometre or a mile.
    public let unitMeters: Double
    /// The unit as it follows a figure: "/km", "/mi", "/100 m", "/100 yd", "/500 m", "km/h" or "mph".
    public let unitText: String
    /// The width of a bin of the histogram, in the figure's own unit: seconds for a pace, kilometres an hour for speed.
    public let binWidth: Double

    /// The measure for `sport` in `system`, or `nil` for a sport without a pace (strength work, anything else).
    public init?(sport: Sport, system: DistanceSystem) {
        let metric = system == .metric
        switch sport {
        case .running, .walking, .hiking:
            style = .pace
            unitMeters = metric ? 1000 : 1609.344
            unitText = metric ? "/km" : "/mi"
            binWidth = 10
        case .cycling:
            style = .speed
            unitMeters = metric ? 1000 : 1609.344
            unitText = metric ? "km/h" : "mph"
            binWidth = 1
        case .swimming:
            // Pools are measured in metres or yards, as the distance is.
            style = .pace
            unitMeters = metric ? 100 : 91.44
            unitText = metric ? "/100 m" : "/100 yd"
            binWidth = 5
        case .rowing:
            style = .pace
            unitMeters = 500
            unitText = "/500 m"
            binWidth = 10
        case .strength, .coreStrengthTraining, .other:
            return nil
        }
    }

    /// The figure for a pace of `secondsPerKilometer`: the seconds a ``unitMeters`` takes, or the speed in kilometres
    /// (miles) an hour.
    public func value(secondsPerKilometer: Double) -> Double {
        switch style {
        case .pace: secondsPerKilometer * unitMeters / 1000
        case .speed: 3600 / secondsPerKilometer * 1000 / unitMeters
        }
    }

    /// The figure for `meters` covered in `seconds`; `nil` when no distance was covered.
    public func value(meters: Double, seconds: Double) -> Double? {
        guard meters > 0, seconds > 0 else { return nil }
        return value(secondsPerKilometer: seconds / meters * 1000)
    }

    /// The value a chart plots for `value`: a pace is negated, so that faster is higher on the axis like speed is.
    public func plotted(_ value: Double) -> Double {
        style == .pace ? -value : value
    }

    /// "6:32 /km", "24.5 km/h": a figure with its unit.
    public func text(_ value: Double) -> String {
        "\(figureText(value)) \(unitText)"
    }

    /// "6:32" or "24.5", the figure alone, as an axis writes it (the unit is in the title).
    public func figureText(_ value: Double) -> String {
        switch style {
        case .pace:
            return Duration.seconds(Int(value.rounded())).formatted(.time(pattern: .minuteSecond))
        case .speed:
            return value.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "en_GB")))
        }
    }

    /// "From 5:30 to 7:10 /km, 14 steps marked, step 3 highlighted."
    func spokenSummary(of data: ActivityChartData, highlightedStepID: Int? = nil) -> String {
        let values = data.pace.map { value(secondsPerKilometer: $0.unclamped ?? $0.value) }
        guard let low = values.min(), let high = values.max() else { return "No \(style == .pace ? "pace" : "speed") recorded" }
        // The faster end first, like the chart reads.
        let (from, to) = style == .pace ? (low, high) : (high, low)
        var summary = "From \(figureText(from)) to \(text(to))"
        if data.planStepCount > 0 { summary += ", \(data.planStepCount) steps marked" }
        summary += ActivityHeartRateChart.highlightText(highlightedStepID, in: data)
        return summary
    }

    /// The step sizes an axis of this measure picks its ticks from, smallest first, in the figure's own unit.
    public var tickSteps: [Double] {
        switch style {
        case .pace: ActivityChartData.paceTickSteps
        case .speed: [1, 2, 5, 10, 20]
        }
    }
}

extension ActivityChartData {
    /// The pace reading nearest to `elapsed` seconds into the activity, for a readout under a finger; `nil` without pace.
    func nearestPacePoint(to elapsed: TimeInterval) -> Point? {
        pace.min { abs($0.elapsed - elapsed) < abs($1.elapsed - elapsed) }
    }

    /// The range the pace axis covers in `measure`'s unit, in the order the chart plots it (``ActivityPaceMeasure/plotted(_:)``):
    /// `nil` without pace.
    func plottedPaceDomain(in measure: ActivityPaceMeasure) -> ClosedRange<Double>? {
        guard let paceDomain else { return nil }
        let ends = [paceDomain.lowerBound, paceDomain.upperBound]
            .map { measure.plotted(measure.value(secondsPerKilometer: $0)) }
        guard let low = ends.min(), let high = ends.max() else { return nil }
        return low...high
    }
}

extension ActivityPaceMeasure {
    /// The split at the best figure (the lowest pace, the highest speed), over a whole unit: a short last split isn't
    /// compared. `nil` when there is none.
    func fastestSplit(in splits: [ActivitySplit]) -> ActivitySplit? {
        let whole = splits.filter { !$0.isPartial }
        switch style {
        case .pace: return whole.min { $0.value < $1.value }
        case .speed: return whole.max { $0.value < $1.value }
        }
    }

    /// The split at the worst figure (the highest pace, the lowest speed), over a whole unit: a short last split isn't
    /// compared. `nil` when there is none.
    func slowestSplit(in splits: [ActivitySplit]) -> ActivitySplit? {
        let whole = splits.filter { !$0.isPartial }
        switch style {
        case .pace: return whole.max { $0.value < $1.value }
        case .speed: return whole.min { $0.value < $1.value }
        }
    }

    /// How good `value` is between the slowest and the fastest whole split, 0 to 1: 1 for the fastest, 0 for the slowest,
    /// in between by the figure (a short last split is placed by its figure and held to 0...1). 1 when there is nothing
    /// to compare (no whole splits, or all the same).
    func relativeStrength(of value: Double, in splits: [ActivitySplit]) -> Double {
        guard let best = fastestSplit(in: splits)?.value, let worst = slowestSplit(in: splits)?.value, best != worst else { return 1 }
        return min(max((value - worst) / (best - worst), 0), 1)
    }
}
