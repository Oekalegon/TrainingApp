import Foundation
import TrainingCore

/// The rows the cards show, made from what the view models hold.
extension WorkoutFigures.Row {
    /// A training load as a card shows it: `nil` when it is unknown or rounds to nothing. Rounded first, as the
    /// format rounds to the nearest whole number: 0.3 is more than zero but would be written "0".
    static func shownLoad(_ load: Double?) -> Double? {
        guard let load, load.rounded() > 0 else { return nil }
        return load
    }

    private static func loadText(_ load: Double?) -> String? {
        shownLoad(load).map { $0.formatted(WorkoutCardStyle.loadFormat) }
    }

    /// A completed activity's actual values. With a planned load but no actual one, a dash stands in for the actual.
    ///
    /// - Parameters:
    ///   - activity: The completed activity.
    ///   - load: Its training load, or `nil` when it couldn't be scored.
    ///   - planned: What its linked plan expected, if it has one.
    static func completed(
        _ activity: Activity, load: Double?, planned: MicroCycleViewModel.LinkedPlanExpectation?
    ) -> Self {
        .init(
            duration: WorkoutCardStyle.durationText(activity.duration),
            distance: activity.distanceMeters.map { WorkoutCardStyle.distanceText(meters: $0) },
            climb: activity.significantClimbMeters.map { WorkoutCardStyle.ascentText(meters: $0) },
            load: loadText(load) ?? (shownLoad(planned?.load) == nil ? nil : "–")
        )
    }

    /// A linked plan's expected values: duration and distance, whichever the workout is defined by (the other is
    /// projected from the athlete's pace), and the load.
    static func expected(_ planned: MicroCycleViewModel.LinkedPlanExpectation) -> Self {
        .init(
            duration: planned.duration.map { WorkoutCardStyle.durationText($0) },
            distance: planned.distanceMeters.map { WorkoutCardStyle.distanceText(meters: $0) },
            load: loadText(planned.load)
        )
    }

    /// A plan without a completed activity: its expected duration, distance and load. The distance is left out when
    /// it can't be forecast, and the load on a missed workout, which never became training load.
    static func upcoming(_ summary: MicroCycleViewModel.PlannedCardSummary, isMissed: Bool) -> Self {
        .init(
            duration: summary.duration.map { WorkoutCardStyle.durationText($0) },
            distance: summary.distanceMeters.map { WorkoutCardStyle.distanceText(meters: $0) },
            load: isMissed ? nil : loadText(summary.load)
        )
    }
}
