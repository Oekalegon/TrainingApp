import Foundation
import TrainingCore

/// The grade-adjusted pace of a hilly run as the pace card draws it (IOS-133): a line over the same time axis as the pace
/// line, the average over the run, and the range the two lines share, so a GAP chart can be read next to the pace chart.
///
/// Only a run that climbed at least ``GradeAdjustedPace/hillyMetersPerKilometer`` per kilometre has one; on a flat run the
/// grade-adjusted pace is almost the pace itself and would only add a second chart that looks like the first.
struct ActivityGradeAdjusted: Equatable, Sendable {
    /// The activity's grade-adjusted pace, to ask for any stretch of it (a split).
    let pace: GradeAdjustedPace
    /// The grade-adjusted pace at each reading of the pace line, in seconds per kilometre, with the pace line's segments;
    /// a reading beyond ``domain`` is drawn at its edge, with the reading itself in `unclamped`, as the pace line does.
    let points: [ActivityChartData.Point]
    /// The range both the pace chart and the GAP chart cover, in seconds per kilometre, so that the two lines are as high or
    /// as low as they are against each other: the pace chart's range, widened at the fast end to hold the GAP line's (the
    /// middle 90 % of its readings, padded), so the top of both charts is the fastest value of either and nothing is cut off
    /// there. The slow end is the pace chart's, which stops at 10 min/km on a run. The view model gives the pace chart this
    /// range too (``ActivityChartData/withPaceDomain(_:)``).
    let domain: ClosedRange<Double>
    /// The grade-adjusted pace over the whole run, in seconds per kilometre.
    let averageSecondsPerKilometer: Double

    /// Half the span the pace line averages each reading over (``ActivityChartData/paceSmoothingSamples`` samples of 5 s), so
    /// a GAP reading is smoothed as its pace reading is.
    static let smoothingHalfSpan: TimeInterval = Double(ActivityChartData.paceSmoothingSamples) * 5 / 2

    /// The grade-adjusted pace of `activity`, or `nil` unless it is a hilly run with altitude and a pace line.
    ///
    /// - Parameters:
    ///   - activity: The completed activity.
    ///   - chartData: What the activity's charts draw; its pace readings say where each GAP reading lies.
    ///   - model: The cost curve: the athlete's own in effect on the run's day (`AthleteProfile.gradeCostModel(asOf:)`), or
    ///     the standard one by default.
    static func make(
        activity: Activity, chartData: ActivityChartData, model: some GradeCostModel = StandardGradeCostModel()
    ) -> ActivityGradeAdjusted? {
        guard chartData.hasPace, let pace = GradeAdjustedPace(activity: activity, model: model), pace.isHilly,
              let average = pace.secondsPerKilometer()
        else { return nil }
        // At most as many readings as a chart draws, so the cost stays small however long the run was.
        let stride = max(1, Int((Double(chartData.pace.count) / Double(ActivityChartData.maximumPoints)).rounded(.up)))
        var readings: [(point: ActivityChartData.Point, value: Double)] = []
        readings.reserveCapacity(chartData.pace.count / stride + 1)
        for point in chartData.pace.enumerated().filter({ $0.offset % stride == 0 }).map(\.element) {
            let span = (point.elapsed - smoothingHalfSpan)...(point.elapsed + smoothingHalfSpan)
            guard let speed = pace.speed(from: span.lowerBound, to: span.upperBound) else { continue }
            readings.append((point, 1000 / speed))
        }
        guard readings.count > 1 else { return nil }

        let sorted = readings.map(\.value).sorted()
        let low = sorted[Int(Double(sorted.count - 1) * 0.05)]
        let high = sorted[Int(Double(sorted.count - 1) * 0.95)]
        let pad = max((high - low) * 0.1, 10)
        let own = (low - pad)...(high + pad)
        let domain: ClosedRange<Double>
        if let paceDomain = chartData.paceDomain {
            domain = min(own.lowerBound, paceDomain.lowerBound)...paceDomain.upperBound
        } else {
            domain = own
        }
        let points = readings.map { reading in
            ActivityChartData.Point(
                elapsed: reading.point.elapsed, value: min(max(reading.value, domain.lowerBound), domain.upperBound),
                segment: reading.point.segment, unclamped: reading.value)
        }
        return ActivityGradeAdjusted(pace: pace, points: points, domain: domain, averageSecondsPerKilometer: average)
    }

    /// The range the GAP chart covers in `measure`'s unit, in the order the chart plots it (``ActivityPaceMeasure/plotted(_:)``).
    func plottedDomain(in measure: ActivityPaceMeasure) -> ClosedRange<Double> {
        let ends = [domain.lowerBound, domain.upperBound].map { measure.plotted(measure.value(secondsPerKilometer: $0)) }
        return (ends.min() ?? 0)...(ends.max() ?? 1)
    }

    /// The average grade-adjusted pace or speed, as the pace card writes the average ("5:48 /km").
    func averageText(in measure: ActivityPaceMeasure) -> String {
        measure.text(measure.value(secondsPerKilometer: averageSecondsPerKilometer))
    }
}
