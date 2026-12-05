import SwiftUI
import TrainingCore

/// One `TSBZone`'s background band for a Form/TSB chart — shared by `FitnessChartView` (the main
/// week graph's "Form" page) and `FitnessTrendDetailChartView` (the metrics detail view's own Form
/// chart, MVP1-45), so the boundaries/colors/labels can't drift between the two places TSB gets
/// plotted with zone shading.
struct TSBZoneBand {
    let lowerBound: Double
    let upperBound: Double
    let zone: TSBZone

    var color: Color { zone.color }
    var label: String { zone.label }

    /// The visible y-domain, wide enough to show every zone as a full band (including a sliver of
    /// `injuryRisk`/`detraining`, whose own real boundaries are unbounded) rather than clipping
    /// the outermost ones to a zero-height edge.
    static let domain: ClosedRange<Double> = -45...40

    /// The zone boundary values, in ascending order — also where a Form chart's horizontal
    /// gridlines and leading axis labels sit, instead of an arbitrary evenly-spaced stride.
    static let boundaries: [Double] = TSBZone.allCases.compactMap { FormZoneLimits.standard.lowerLimit(of: $0) }

    /// One band per zone, between ``FormZoneLimits/standard``'s limits and, for the outermost two, the
    /// ``domain``'s edge. `AthleteProfile` doesn't carry its own tuned guardrails yet, so the defaults are
    /// the only ones any athlete in this app actually has.
    static let all: [TSBZoneBand] = TSBZone.allCases.map { zone in
        TSBZoneBand(
            lowerBound: FormZoneLimits.standard.lowerLimit(of: zone) ?? domain.lowerBound,
            upperBound: FormZoneLimits.standard.upperLimit(of: zone) ?? domain.upperBound,
            zone: zone
        )
    }
}
