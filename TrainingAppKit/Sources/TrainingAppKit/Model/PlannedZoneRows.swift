import Foundation
import TrainingCore

/// The Planned Workout view's "Expected Time in Zones" (IOS-168, `docs/design/planned-workout-view.md`): the time the
/// steps plan in each heart-rate zone, with heart rate passing through the zones in between from one step to the next
/// (IOS-173), then the time in steps without a target.
struct PlannedZoneRows: Equatable, Sendable {
    /// One zone's planned time, or the time without a target.
    struct Row: Identifiable, Equatable, Sendable {
        var id: Int { zone?.rawValue ?? 0 }
        /// `nil` for the steps without a target.
        let zone: HeartRateZone?
        let seconds: TimeInterval
        /// The row's share of the workout's time, "No target" included.
        let fraction: Double

        /// "Zone 2", or "No Target".
        var title: String { zone.map { "Zone \($0.rawValue)" } ?? "No Target" }

        var percentText: String { fraction.formatted(.percent.precision(.fractionLength(0))) }
    }

    /// Zones 1 to 5, each whether or not it has time, so the bars compare; then "No Target" when some steps have none.
    let rows: [Row]
    /// Whether the times are forecast: a distance or open step lasts as long as the athlete's pace makes it.
    let isForecast: Bool

    /// The rows of `steps`; `nil` when no step has a target, as there is nothing to show by zone.
    ///
    /// Heart rate doesn't jump from one zone to another between steps: it rises or falls through the zones in between
    /// (IOS-173). So at the start of a step in another zone than the one before, some of its time counts in the zones
    /// passed on the way (``passage(from:to:stepSeconds:)``). A step without a target breaks the chain: the next one
    /// with a target counts from its start.
    ///
    /// - Parameters:
    ///   - steps: The workout's steps in order, as ``IntensityProfile/timedSteps(_:athlete:)`` gives them.
    ///   - isForecast: Whether some step lasts as long as the athlete's pace makes it.
    init?(steps: [IntensityProfile.PlannedStep], isForecast: Bool) {
        var zoneSeconds = [TimeInterval](repeating: 0, count: 5)
        var noTargetSeconds: TimeInterval = 0
        var previous: HeartRateZone?
        for step in steps where step.seconds > 0 {
            guard step.hasTarget else {
                noTargetSeconds += step.seconds
                previous = nil
                continue
            }
            var remaining = step.seconds
            if let previous {
                for (zone, seconds) in Self.passage(from: previous, to: step.zone, stepSeconds: step.seconds) {
                    zoneSeconds[zone.rawValue - 1] += seconds
                    remaining -= seconds
                }
            }
            zoneSeconds[step.zone.rawValue - 1] += remaining
            previous = step.zone
        }
        let total = zoneSeconds.reduce(0, +) + noTargetSeconds
        guard zoneSeconds.contains(where: { $0 > 0 }), total > 0 else { return nil }
        var rows = HeartRateZone.allCases.map { zone in
            let seconds = zoneSeconds[zone.rawValue - 1]
            return Row(zone: zone, seconds: seconds, fraction: seconds / total)
        }
        if noTargetSeconds > 0 {
            rows.append(Row(zone: nil, seconds: noTargetSeconds, fraction: noTargetSeconds / total))
        }
        self.rows = rows
        self.isForecast = isForecast
    }

    /// Roughly how long heart rate takes to rise through one zone at the start of a harder step.
    static let riseSecondsPerZone: TimeInterval = 20
    /// Roughly how long it takes to fall through one zone at the start of an easier step: slower than it rises.
    static let fallSecondsPerZone: TimeInterval = 40
    /// The most of a step the passage takes, so that even a short step spends some time in its own zone.
    static let largestPassageShare = 0.75

    /// The time at the start of a step in zone `to`, after one in zone `from`, that heart rate spends on its way: half a
    /// zone's passage still in `from`, a whole one in each zone in between. Nothing when the zones are the same. In
    /// proportion shorter when it would take more than ``largestPassageShare`` of the step.
    static func passage(
        from: HeartRateZone, to: HeartRateZone, stepSeconds: TimeInterval
    ) -> [(zone: HeartRateZone, seconds: TimeInterval)] {
        guard from != to else { return [] }
        let perZone = to.rawValue > from.rawValue ? riseSecondsPerZone : fallSecondsPerZone
        let direction = to.rawValue > from.rawValue ? 1 : -1
        let between = stride(from: from.rawValue + direction, to: to.rawValue, by: direction)
            .compactMap(HeartRateZone.init(rawValue:))
        let passage = [(zone: from, seconds: perZone / 2)] + between.map { (zone: $0, seconds: perZone) }
        let total = passage.reduce(0) { $0 + $1.seconds }
        let scale = min(1, stepSeconds * largestPassageShare / total)
        return passage.map { (zone: $0.zone, seconds: $0.seconds * scale) }
    }

    /// The largest share, which the longest bar stands for.
    var largestFraction: Double { rows.map(\.fraction).max() ?? 0 }
}

extension PlannedWorkoutDetailViewModel {
    /// The workout's expected time in each zone (IOS-168), with today's zones and the passages between them (IOS-173);
    /// `nil` when the workout is gone or no step has a target.
    var expectedZoneRows: PlannedZoneRows? {
        guard let workout else { return nil }
        let athlete = model.athlete
        return PlannedZoneRows(
            steps: IntensityProfile.timedSteps(workout, athlete: athlete),
            isForecast: PlannedIntensityClassifier().plannedTimeInZones(workout, athlete: athlete).isForecast)
    }
}
