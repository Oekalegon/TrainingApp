import Foundation
import TrainingCore

/// The Planned Workout view's "Expected Time in Zones" (IOS-168, `docs/design/planned-workout-view.md`): the time the
/// steps plan in each heart-rate zone, learned from the athlete's earlier runs and with heart rate passing through the
/// zones in between from one step to the next (IOS-173, TrainingKit's `expectedTimeInZones`), then the time in steps
/// without a target.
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
        activityCount = times.activityCount
    }

    /// How many earlier runs the split was learned from; 0 when it comes from the steps alone.
    let activityCount: Int

    /// What the split is based on, for the card's footer.
    var basis: String {
        let source = switch activityCount {
        case 0: "From the steps, with the time your heart rate takes to rise and fall between them; no similar runs yet."
        case 1: "From your heart rate in 1 similar run and the steps."
        case let count: "From your heart rate in \(count) similar runs and the steps."
        }
        let forecast = isForecast ? " Steps ended by a distance or by you are forecast from your paces." : ""
        return source + " With your zones as set today." + forecast
    }

    /// The largest share, which the longest bar stands for.
    var largestFraction: Double { rows.map(\.fraction).max() ?? 0 }
}

extension PlannedWorkoutDetailViewModel {
    /// The workout's expected time in each zone (IOS-168), with today's zones, learned from the athlete's earlier runs
    /// before the plan's day where they say something (IOS-173); `nil` when the workout is gone or no step has a target.
    var expectedZoneRows: PlannedZoneRows? {
        guard let workout else { return nil }
        return PlannedZoneRows(PlannedIntensityClassifier().expectedTimeInZones(
            workout, athlete: model.athlete, paceHistory: model.paceHistory, before: plan.date))
    }
}
