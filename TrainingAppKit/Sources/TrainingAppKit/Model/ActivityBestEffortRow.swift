import Foundation
import TrainingCore

/// One bar of the best efforts graph in the activity's Pace section (IOS-140): the fastest stretch of a standard distance.
struct ActivityBestEffortRow: Identifiable, Equatable {
    let id: BestEffortDistance
    /// The seconds since the activity began at which the effort started and ended, on the pace chart's time axis.
    let span: ClosedRange<Double>
    /// The elapsed seconds the effort took.
    let seconds: Double
    /// Its pace or speed, as ``ActivityPaceMeasure`` writes it.
    let value: Double
    /// How good ``value`` is between the slowest (0) and the fastest (1) of the efforts, for the bar's brightness.
    let strength: Double

    /// A row per effort of a distance this version knows, shortest first and one per distance; empty when the efforts
    /// are not worked out (`nil`) or there are none.
    ///
    /// - Parameters:
    ///   - efforts: The activity's best efforts.
    ///   - measure: The pace or speed to write them in.
    ///   - end: Where the pace chart's time axis ends; no stretch is marked past it.
    static func make(
        efforts: [BestEffort]?, measure: ActivityPaceMeasure, end: Double = .infinity
    ) -> [ActivityBestEffortRow] {
        var seen: Set<BestEffortDistance> = []
        let found: [(distance: BestEffortDistance, effort: BestEffort, value: Double)] = (efforts ?? []).compactMap { effort in
            guard let distance = effort.distance,
                  let value = measure.value(meters: effort.distanceMeters, seconds: effort.duration),
                  seen.insert(distance).inserted
            else { return nil }
            return (distance, effort, value)
        }
        // Plotted values rise with speed whatever the measure.
        let plotted = found.map { measure.plotted($0.value) }
        let slowest = plotted.min() ?? 0
        let fastest = plotted.max() ?? 0
        return found.sorted { $0.distance.meters < $1.distance.meters }.map { row in
            // A run a little short of the distance has its time scaled up, so the stretch can reach past the end.
            let from = min(max(row.effort.startOffset, 0), end)
            let to = min(max(row.effort.startOffset, 0) + row.effort.duration, end)
            return ActivityBestEffortRow(
                id: row.distance, span: from...to, seconds: row.effort.duration, value: row.value,
                strength: fastest == slowest ? 1 : (measure.plotted(row.value) - slowest) / (fastest - slowest))
        }
    }

    /// The share of the axis the slowest effort's bar covers.
    static let shortestTail = 0.35
    /// How much of the pace a faster effort gains on the slowest is added to its bar. Under 1, so a faster bar still starts
    /// further right than a slower one.
    static let tailGrowth = 0.3

    /// The pace axis the bars are drawn on, as plotted (``ActivityPaceMeasure/plotted(_:)``): it ends at the fastest
    /// effort and does not start at zero, so the bars end clearly apart, with room left of the slowest for its bar.
    /// Efforts close together keep an axis of a tenth of the fastest figure, so a second doesn't look like much.
    static func plottedDomain(of rows: [ActivityBestEffortRow], measure: ActivityPaceMeasure) -> ClosedRange<Double> {
        let plotted = rows.map { measure.plotted($0.value) }
        guard let slowest = plotted.min(), let fastest = plotted.max() else { return 0...1 }
        let width = max((fastest - slowest) / 0.6, abs(fastest) * 0.1)
        return (fastest - width)...fastest
    }

    /// The round paces (or speeds) the axis writes within `domain`, as plotted.
    static func plottedTicks(in domain: ClosedRange<Double>, measure: ActivityPaceMeasure) -> [Double] {
        // A pace is negated on the axis, so its figures run the other way.
        let figures = measure.style == .pace ? (-domain.upperBound)...(-domain.lowerBound) : domain
        return ActivityChartData.niceTicks(in: figures, steps: measure.tickSteps, maximumCount: 4)
            .map { measure.plotted($0) }
    }

    /// Where each bar lies on ``plottedDomain(of:measure:)``: it ends at the effort's pace and fades in over a length that
    /// is nearly the same for all, a little longer the faster, so every bar starts at its own place.
    static func plottedSpans(
        of rows: [ActivityBestEffortRow], measure: ActivityPaceMeasure
    ) -> [BestEffortDistance: ClosedRange<Double>] {
        let domain = plottedDomain(of: rows, measure: measure)
        let width = domain.upperBound - domain.lowerBound
        let slowest = rows.map { measure.plotted($0.value) }.min() ?? 0
        return Dictionary(uniqueKeysWithValues: rows.map { row in
            let end = measure.plotted(row.value)
            let tail = width * shortestTail + (end - slowest) * tailGrowth
            return (row.id, (end - tail)...end)
        })
    }

    /// "From 12:34 to 16:39": where in the activity the effort was.
    var spanText: String {
        "From \(Self.clock(span.lowerBound)) to \(Self.clock(span.upperBound))"
    }

    /// What VoiceOver reads for the bar: how long it took, how fast that is, and where in the activity it was.
    func spokenValue(measure: ActivityPaceMeasure) -> String {
        "\(WorkoutBlockCard.durationText(seconds)), \(measure.text(value)), \(spanText.lowercased()) into the activity"
    }

    private static func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded()).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

extension BestEffortDistance {
    /// The distance's name beside its bar, the same whatever the units: they are the distances runners race.
    var title: String {
        switch self {
        case .meters400: "400 m"
        case .meters800: "800 m"
        case .kilometer1: "1 km"
        case .mile1: "1 mile"
        case .kilometers5: "5 km"
        case .kilometers10: "10 km"
        case .halfMarathon: "Half marathon"
        case .marathon: "Marathon"
        }
    }

    /// The name as VoiceOver says it, without abbreviations.
    var spokenTitle: String {
        switch self {
        case .meters400: "400 meters"
        case .meters800: "800 meters"
        case .kilometer1: "1 kilometer"
        case .mile1: "1 mile"
        case .kilometers5: "5 kilometers"
        case .kilometers10: "10 kilometers"
        case .halfMarathon: "Half marathon"
        case .marathon: "Marathon"
        }
    }
}
