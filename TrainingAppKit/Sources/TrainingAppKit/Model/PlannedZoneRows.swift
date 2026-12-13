import Foundation
import TrainingCore

/// The Planned Workout view's "Expected Time in Zones" (IOS-168, `docs/design/planned-workout-view.md`): the time the
/// steps plan in each heart-rate zone, then the time in steps without a target.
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

    /// The rows of `times`; `nil` when no step has a target, as there is nothing to show by zone.
    init?(_ times: PlannedTimeInZones) {
        guard times.hasTargets, times.totalSeconds > 0 else { return nil }
        let total = times.totalSeconds
        var rows = HeartRateZone.allCases.map { zone in
            let seconds = times.seconds(inZone: zone.rawValue)
            return Row(zone: zone, seconds: seconds, fraction: seconds / total)
        }
        if times.noTargetSeconds > 0 {
            rows.append(Row(zone: nil, seconds: times.noTargetSeconds, fraction: times.noTargetSeconds / total))
        }
        self.rows = rows
        isForecast = times.isForecast
    }

    /// The largest share, which the longest bar stands for.
    var largestFraction: Double { rows.map(\.fraction).max() ?? 0 }
}

extension PlannedWorkoutDetailViewModel {
    /// The workout's expected time in each zone (IOS-168), with today's zones; `nil` when the workout is gone or no step
    /// has a target.
    var expectedZoneRows: PlannedZoneRows? {
        guard let workout else { return nil }
        return PlannedZoneRows(PlannedIntensityClassifier().plannedTimeInZones(workout, athlete: model.athlete))
    }
}
