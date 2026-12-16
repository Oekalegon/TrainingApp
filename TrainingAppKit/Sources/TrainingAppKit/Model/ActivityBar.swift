import Foundation
import TrainingCore

/// One bar of a chart over the pace chart's time axis: a split (IOS-138) or a step of the plan (IOS-141), spanning the
/// time it took, as high as its pace or speed, and as strong a colour as that is good: among its fellows (a step of the plan) or on
/// the pace chart's axis (a split, IOS-133).
struct ActivityBar: Identifiable, Equatable {
    let id: Int
    /// The seconds since the activity began at which it started and ended.
    let span: ClosedRange<Double>
    /// The pace or speed, as ``ActivityPaceMeasure`` writes it.
    let value: Double
    /// How good ``value`` is between the slowest (0) and the fastest (1).
    let strength: Double

    /// The opacity of the slowest bar; the fastest's is 1.
    static let faintest = 0.2

    /// How strong the colour of a bar of ``strength`` is, from ``faintest`` to 1: the faster, the brighter. The splits, the
    /// plan's steps and the best efforts (IOS-140) map their strength to it alike; what they grade against differs (see
    /// ``make(splits:measure:axis:)``).
    static func opacity(strength: Double) -> Double {
        faintest + (1 - faintest) * strength
    }

    /// The slowest plotted value a bar is drawn and compared at, given the pace chart's range: half that range below it,
    /// and never slower than a stop (under 0.5 m/s, which the pace line leaves out too). A step slower than this, a rest
    /// stood still with the position drifting, would otherwise squeeze every other bar to the same height and blue.
    static func slowestShown(_ pace: ClosedRange<Double>, measure: ActivityPaceMeasure) -> Double {
        let stop = measure.plotted(measure.value(secondsPerKilometer: 2000))
        return max(pace.lowerBound - (pace.upperBound - pace.lowerBound) / 2, stop)
    }

    /// How good `value` is on an axis covering `axis` (as plotted, see ``ActivityPaceMeasure/plotted(_:)``): 0 at its slow
    /// edge, 1 at its fast edge, held to that. The same figure is as strong on any chart sharing the axis, so a grade-adjusted
    /// split of 5:00 /km is stronger than a pace split of 6:00 /km (IOS-133).
    static func strength(of value: Double, on axis: ClosedRange<Double>, measure: ActivityPaceMeasure) -> Double {
        let span = axis.upperBound - axis.lowerBound
        guard span > 0 else { return 1 }
        return min(max((measure.plotted(value) - axis.lowerBound) / span, 0), 1)
    }

    /// A bar per split the distance track reaches.
    ///
    /// - Parameters:
    ///   - rows: The splits.
    ///   - measure: How a figure is written and plotted.
    ///   - axis: The range the chart plots the bars on, as plotted. With it a bar is as strong as its figure is good on that
    ///     axis (``strength(of:on:measure:)``), so that it is graded alike on the grade-adjusted chart, which shares it. Without
    ///     it, a bar is graded among the whole splits (the short last split isn't compared), the fastest at 1 and the slowest at 0.
    static func make(
        splits rows: [ActivitySplitRow], measure: ActivityPaceMeasure, axis: ClosedRange<Double>? = nil
    ) -> [ActivityBar] {
        let splits = rows.map(\.split)
        return rows.compactMap { row in
            row.span.map {
                ActivityBar(
                    id: row.id, span: $0, value: row.split.value,
                    strength: axis.map { Self.strength(of: row.split.value, on: $0, measure: measure) }
                        ?? measure.relativeStrength(of: row.split.value, in: splits))
            }
        }
    }

    /// A bar per split with a grade-adjusted pace (IOS-133), as high as that is: the bars of the chart under the splits'.
    /// Empty for a run that isn't hilly.
    ///
    /// - Parameter axis: The range the chart plots on, as for ``make(splits:measure:axis:)``: the pace chart's, which the
    ///   grade-adjusted chart shares, so a bar is graded as a pace bar of the same figure would be.
    static func make(
        gradeAdjustedSplits rows: [ActivitySplitRow], measure: ActivityPaceMeasure, axis: ClosedRange<Double>? = nil
    ) -> [ActivityBar] {
        let adjusted = rows.compactMap { row in row.gradeAdjustedValue.map { (row, $0) } }
        let splits = adjusted.map { row, value in
            ActivitySplit(
                id: row.split.id, meters: row.split.meters, seconds: row.split.seconds, value: value, isPartial: row.split.isPartial)
        }
        return adjusted.compactMap { row, value in
            row.span.map {
                ActivityBar(
                    id: row.id, span: $0, value: value,
                    strength: axis.map { Self.strength(of: value, on: $0, measure: measure) }
                        ?? measure.relativeStrength(of: value, in: splits))
            }
        }
    }

    /// A bar per planned step that was recorded with a distance; a skipped step, and one that covered no ground, has none.
    ///
    /// - Parameters:
    ///   - steps: The planned steps, which name the recorded step each was done as.
    ///   - spans: Where on the time axis each recorded step lies.
    ///   - slowestShown: The plotted value below which a step counts as a stop (``slowestShown(_:measure:)``): it keeps
    ///     its bar, at the faintest, and is left out of the scale the others are compared on.
    static func make(
        steps: [ActivityPlanComparison.StepRow], spans: [ActivityChartData.StepSpan], measure: ActivityPaceMeasure,
        slowestShown: Double = -.infinity
    ) -> [ActivityBar] {
        let found: [(id: Int, span: ClosedRange<Double>, value: Double)] = steps.compactMap { step in
            guard let secondsPerKilometer = step.actual?.secondsPerKilometer,
                  let span = spans.first(where: { $0.id == step.recordedStepID }), span.end > span.start
            else { return nil }
            return (step.id, span.start...span.end, measure.value(secondsPerKilometer: secondsPerKilometer))
        }
        // Plotted values rise with speed whatever the measure.
        let moving = found.map { measure.plotted($0.value) }.filter { $0 >= slowestShown }
        let slowest = moving.min() ?? 0
        let fastest = moving.max() ?? 0
        return found.map { bar in
            let value = measure.plotted(bar.value)
            let strength = value < slowestShown ? 0 : fastest == slowest ? 1 : (value - slowest) / (fastest - slowest)
            return ActivityBar(id: bar.id, span: bar.span, value: bar.value, strength: strength)
        }
    }
}
