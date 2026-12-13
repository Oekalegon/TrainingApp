import Foundation
import TrainingCore

/// What the top of the Planned Workout view and its details grid show (IOS-166), in the activity screen's design: the
/// sport and day under the name, the intensity's colour, the tags, and the expected figures.
extension PlannedWorkoutDetailViewModel {
    /// The workout's intended intensity, from its steps, as its card shows it (MVP2-43, IOS-101): the colour of the sport
    /// under the name and of the sport's picture without a course. `nil` when it can't be told.
    public var intensity: IntensityAssessment? {
        model.intensity(of: plan)
    }

    /// The tags an activity linked to this plan would get (IOS-120): the template's, or else the one of the session
    /// type. Empty when the workout is gone.
    public var tags: [ActivityTag] {
        model.tags(
            chosen: nil, linkedPlanID: plan.id, plans: model.plans, workouts: model.workouts, templates: model.templates)
    }

    /// The sport and venue under the name, such as "Trail Run".
    public func headerSport(_ summary: MicroCycleViewModel.PlannedCardSummary) -> String {
        summary.sport.displayName(venue: summary.venue)
    }

    /// The plan's day, such as "Saturday 20 September": a plan has a day, not a time.
    public var dayText: String {
        var format = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)
        format.timeZone = timeZone
        return plan.date.formatted(format)
    }

    /// The details grid's figures under "Expected" (IOS-166): duration, distance and load, then the course's ascent. A
    /// forecast or estimated value is marked, so the grid shows it grey. A figure without a value is left out.
    ///
    /// - Parameters:
    ///   - summary: The plan's summary, read once by the caller.
    ///   - ascentMeters: The course's ascent; `nil` without a course or its heights.
    ///   - distanceSystem: Kilometres or miles; the caller's choice, so tests don't depend on the device.
    public func figures(
        summary: MicroCycleViewModel.PlannedCardSummary, ascentMeters: Double?,
        distanceSystem: DistanceSystem = .deviceDefault
    ) -> [ActivityDetailFigure] {
        var figures: [ActivityDetailFigure] = []
        let expected = expected(from: summary)
        if let expected {
            figures.append(.init(
                kind: .time, label: "Duration", value: ActivityDetailViewModel.timeText(expected.duration),
                isEstimated: expected.isDurationForecast))
            if let meters = expected.distanceMeters, meters > 0 {
                figures.append(.init(
                    kind: .distance, label: "Distance", value: WorkoutBlockCard.distanceText(meters, in: distanceSystem),
                    isEstimated: expected.isDistanceForecast))
            }
        }
        if let load = summary.load {
            figures.append(.init(
                kind: .load, label: "Load", value: load.formatted(.number.precision(.fractionLength(0))),
                isEstimated: summary.isLoadEstimated))
        }
        if let ascentMeters, ascentMeters >= 1 {
            figures.append(.init(
                kind: .ascent, label: "Ascent", value: ActivityDetailViewModel.heightText(ascentMeters, in: distanceSystem)))
        }
        return figures
    }

    /// Said under the grid: what the forecast is based on, and that the load is an estimate. `nil` when nothing is.
    public func footnote(_ summary: MicroCycleViewModel.PlannedCardSummary) -> String? {
        var lines: [String] = []
        if let basis = expected(from: summary)?.basis { lines.append(basis) }
        if summary.load != nil, summary.isLoadEstimated { lines.append("Load is an estimate.") }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }
}

extension PlannedWorkoutDetailViewModel {
    /// The workout's steps for the Steps card and its detail screen (IOS-167), with the intensity profile they are drawn
    /// on; `nil` when the workout is gone or has no steps.
    func stepTable(distanceSystem: DistanceSystem = .deviceDefault) -> PlannedStepTable? {
        guard let workout else { return nil }
        let table = PlannedStepTable(workout, athlete: model.athlete, distanceSystem: distanceSystem)
        return table.rows.isEmpty ? nil : table
    }
}
