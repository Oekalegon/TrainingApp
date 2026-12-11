import Foundation
import TrainingCore

/// The planned workout card and its detail screen (IOS-126): what was planned against what was done, with the
/// difference, and how well each step was followed (``PlanAdherence``, IOS-125).
///
/// Made once by ``ActivityDetailViewModel`` for an activity linked to a planned workout. The step rows come from the
/// step cards the plan link builds (``PlanLinkContext/linkedPlanSteps``), so the card and the plan's own step list say a step
/// the same way.
public struct ActivityPlanComparison: Equatable {
    /// One line of the card: a figure planned, done and the difference.
    public struct Figure: Equatable, Identifiable {
        /// What the figure measures.
        public enum Kind: Equatable { case duration, distance }
        /// What the figure measures, which the card colors it by.
        public let kind: Kind
        /// "Duration" or "Distance".
        public let label: String
        /// What the workout planned, e.g. "45:00".
        public let planned: String
        /// Whether ``planned`` is forecast from the athlete's paces rather than fixed by the steps; the card writes it in a
        /// quieter color.
        public let isPlannedEstimated: Bool
        /// What the activity did, e.g. "46:12".
        public let done: String
        /// Done minus planned with its sign, e.g. "+1:12" or "−0.4 km"; the zero difference is "0".
        public let difference: String
        /// The difference as a share of what was planned, with its sign, e.g. "+6 %" or "−3 %"; "0 %" when it rounds to
        /// nothing.
        public let relativeDifference: String
        public var id: String { label }
    }

    /// One planned step with what was done in it.
    public struct StepRow: Identifiable, Equatable {
        /// The step's position among the workout's steps with repetitions expanded.
        public let id: Int
        /// The role's name, e.g. "Warm-up".
        public let title: String
        /// What ends the step, e.g. "5:00" or "400 m".
        public let goal: String
        /// The intensity the step aims for, e.g. "HR Zone 2"; `nil` without a target.
        public let target: String?
        /// The symbol before ``target``.
        public let targetSymbol: String?
        /// "2 of 5" for a step in a repeating block; `nil` otherwise.
        public let repeatText: String?
        /// What the Watch recorded for the step; `nil` when it was skipped or the activity has no recorded steps.
        public let actual: WorkoutStepActual?
        /// Whether the step was skipped (the activity has recorded steps, and none of them is this one).
        public let isSkipped: Bool
        /// The recorded step's id on the charts, which a tap on the row highlights; `nil` without one.
        public let recordedStepID: Int?
        /// How much of the step was done, 0 to 1; `nil` without a score.
        public let completed: Double?
        /// The share of the step's judged time spent in its target, 0 to 1; `nil` when it was not judged.
        public let onTarget: Double?
    }

    /// The planned workout's name.
    public let workoutName: String
    /// Duration, and distance when the plan fixes one.
    public let figures: [Figure]
    /// How much of the plan was done, 0 to 1; `nil` without recorded steps to score.
    public let completed: Double?
    /// The share of the judged time spent in the targets, 0 to 1; `nil` when nothing was judged.
    public let onTarget: Double?
    /// One row per planned step, in the order they are run.
    public let steps: [StepRow]
    /// The stretch after the plan's last step, shown but not scored; `nil` without one.
    public let afterPlan: WorkoutAfterPlanCard?

    /// Whether the rows have recorded figures and scores.
    public var isScored: Bool { completed != nil }

    /// The comparison for `activity` against `workout`, or `nil` when there is no workout.
    ///
    /// - Parameters:
    ///   - activity: The completed activity.
    ///   - workout: The workout of the plan it completed.
    ///   - athlete: Supplies the zones and paces that forecast the plan's duration and score the steps.
    ///   - blocks: The step cards of the plan link, with the recorded steps laid over them when `areRecorded`.
    ///   - areRecorded: Whether `blocks` carry what the Watch recorded.
    ///   - afterPlan: The stretch after the plan, if the athlete went on.
    ///   - system: How distances are written.
    static func make(
        activity: Activity, workout: StructuredWorkout?, athlete: AthleteProfile, blocks: [WorkoutBlockCard],
        areRecorded: Bool, afterPlan: WorkoutAfterPlanCard?, system: DistanceSystem = .deviceDefault
    ) -> ActivityPlanComparison? {
        guard let workout else { return nil }
        let adherence = areRecorded ? PlanAdherenceCalculator.score(activity, against: workout, athlete: athlete) : nil
        return ActivityPlanComparison(
            workoutName: workout.name,
            figures: figures(activity: activity, workout: workout, athlete: athlete, system: system),
            completed: adherence?.completed,
            onTarget: adherence?.onTarget,
            steps: rows(blocks: blocks, adherence: adherence),
            afterPlan: afterPlan
        )
    }

    private static func figures(
        activity: Activity, workout: StructuredWorkout, athlete: AthleteProfile, system: DistanceSystem
    ) -> [Figure] {
        var figures: [Figure] = []
        let steps = workout.blocks.flatMap { block in Array(repeating: block.steps, count: max(block.repetitions, 1)).flatMap { $0 } }
        // An open step has no planned length, only the estimator's default: no figure rather than a made-up one.
        guard !steps.isEmpty, !steps.contains(where: { $0.goal == .open }) else { return figures }
        let projection = StatisticsCalculator().projection(for: workout, athlete: athlete)

        let isExactDuration = steps.allSatisfy { if case .time = $0.goal { true } else { false } }
        let planned = WorkoutDurationEstimator().duration(for: workout, athlete: athlete)
        if planned > 0 {
            figures.append(figure(
                kind: .duration, label: "Duration", planned: planned, done: activity.duration, isEstimated: !isExactDuration
            ) { WorkoutBlockCard.durationText(abs($0)) } text: { WorkoutBlockCard.durationText($0) })
        }

        // Exact when every step is a distance step; otherwise forecast from the athlete's paces, and left out when
        // there is nothing to forecast from (no heart rate zone settings).
        let goals = steps.compactMap { step -> Double? in if case .distance(let meters) = step.goal { meters } else { nil } }
        let isExactDistance = goals.count == steps.count
        let plannedDistance = isExactDistance ? goals.reduce(0, +) : projection.distanceMeters
        if let plannedDistance, plannedDistance > 0, let done = activity.distanceMeters {
            figures.append(figure(
                kind: .distance, label: "Distance", planned: plannedDistance, done: done, isEstimated: !isExactDistance
            ) { WorkoutBlockCard.actualDistanceText(abs($0), in: system) } text: {
                WorkoutBlockCard.actualDistanceText($0, in: system)
            })
        }
        return figures
    }

    /// A figure's planned and done values with the difference and its share of the plan.
    ///
    /// - Parameters:
    ///   - isEstimated: Whether `planned` is a forecast, which the figure records.
    ///   - magnitude: Writes an unsigned difference.
    ///   - text: Writes a value.
    private static func figure(
        kind: Figure.Kind, label: String, planned: Double, done: Double, isEstimated: Bool,
        magnitude: (Double) -> String, text: (Double) -> String
    ) -> Figure {
        Figure(
            kind: kind, label: label, planned: text(planned), isPlannedEstimated: isEstimated, done: text(done),
            difference: signed(done - planned, text: magnitude), relativeDifference: relative(done - planned, of: planned)
        )
    }

    /// "+6 %" or "−3 %" from the difference and the plan it is a share of; "0 %" when it rounds to nothing.
    static func relative(_ difference: Double, of planned: Double) -> String {
        let percent = (difference / planned * 100).rounded()
        guard percent != 0 else { return "0 %" }
        return (percent > 0 ? "+" : "−") + "\(Int(abs(percent))) %"
    }

    /// "+1:12" or "−0:30" from the difference; "0" when it rounds to nothing.
    private static func signed(_ difference: Double, text: (Double) -> String) -> String {
        let rounded = text(difference)
        guard abs(difference) >= 1 else { return "0" }
        return (difference > 0 ? "+" : "−") + rounded
    }

    private static func rows(blocks: [WorkoutBlockCard], adherence: PlanAdherence?) -> [StepRow] {
        var rows: [StepRow] = []
        for block in blocks {
            for step in block.steps {
                let score = adherence.flatMap { $0.steps.indices.contains(step.id) ? $0.steps[step.id] : nil }
                rows.append(StepRow(
                    id: step.id, title: step.title, goal: step.detail, target: step.target, targetSymbol: step.targetSymbol,
                    repeatText: block.repetitionNumber.map { "\($0) of \(block.repetitions)" },
                    actual: step.actual, isSkipped: step.isNotRecorded, recordedStepID: step.recordedStepID,
                    completed: score?.completed, onTarget: score?.onTarget
                ))
            }
        }
        return rows
    }
}

extension ActivityPlanComparison {
    /// Where the planned step `id` was run, on the charts' time axis, from the recorded steps in `spans`; `nil` for a
    /// step that wasn't recorded.
    func span(ofStep id: Int, in spans: [ActivityChartData.StepSpan]) -> ClosedRange<Double>? {
        guard let recorded = steps.first(where: { $0.id == id })?.recordedStepID,
              let span = spans.first(where: { $0.id == recorded })
        else { return nil }
        return span.start...max(span.start, span.end)
    }
}
