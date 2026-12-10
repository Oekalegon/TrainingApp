import Foundation
import TrainingCore

/// One bar of a chart over the pace chart's time axis: a split (IOS-138) or a step of the plan (IOS-141), spanning the
/// time it took, as high as its pace or speed, and as strong a blue as that is good among its fellows.
struct ActivityBar: Identifiable, Equatable {
    let id: Int
    /// The seconds since the activity began at which it started and ended.
    let span: ClosedRange<Double>
    /// The pace or speed, as ``ActivityPaceMeasure`` writes it.
    let value: Double
    /// How good ``value`` is between the slowest (0) and the fastest (1).
    let strength: Double

    /// A bar per split the distance track reaches; the short last split isn't compared for the strength.
    static func make(splits rows: [ActivitySplitRow], measure: ActivityPaceMeasure) -> [ActivityBar] {
        let splits = rows.map(\.split)
        return rows.compactMap { row in
            row.span.map {
                ActivityBar(id: row.id, span: $0, value: row.split.value,
                            strength: measure.relativeStrength(of: row.split.value, in: splits))
            }
        }
    }

    /// A bar per planned step that was recorded with a distance; a skipped step, and one that covered no ground, has none.
    ///
    /// - Parameters:
    ///   - steps: The planned steps, which name the recorded step each was done as.
    ///   - spans: Where on the time axis each recorded step lies.
    static func make(
        steps: [ActivityPlanComparison.StepRow], spans: [ActivityChartData.StepSpan], measure: ActivityPaceMeasure
    ) -> [ActivityBar] {
        let found: [(id: Int, span: ClosedRange<Double>, value: Double)] = steps.compactMap { step in
            guard let secondsPerKilometer = step.actual?.secondsPerKilometer,
                  let span = spans.first(where: { $0.id == step.recordedStepID }), span.end > span.start
            else { return nil }
            return (step.id, span.start...span.end, measure.value(secondsPerKilometer: secondsPerKilometer))
        }
        // Plotted values rise with speed whatever the measure.
        let plotted = found.map { measure.plotted($0.value) }
        guard let slowest = plotted.min(), let fastest = plotted.max() else { return [] }
        return found.map { bar in
            let strength = fastest == slowest ? 1 : (measure.plotted(bar.value) - slowest) / (fastest - slowest)
            return ActivityBar(id: bar.id, span: bar.span, value: bar.value, strength: strength)
        }
    }
}
