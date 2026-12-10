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

    /// A row per effort of a distance this version knows, shortest first; empty when the efforts are not worked out
    /// (`nil`) or there are none.
    static func make(efforts: [BestEffort]?, measure: ActivityPaceMeasure) -> [ActivityBestEffortRow] {
        let found: [(distance: BestEffortDistance, effort: BestEffort, value: Double)] = (efforts ?? []).compactMap { effort in
            guard let distance = effort.distance,
                  let value = measure.value(meters: effort.distanceMeters, seconds: effort.duration)
            else { return nil }
            return (distance, effort, value)
        }
        return found.sorted { $0.distance.meters < $1.distance.meters }.map { row in
            let start = max(row.effort.startOffset, 0)
            return ActivityBestEffortRow(
                id: row.distance, span: start...(start + row.effort.duration), seconds: row.effort.duration,

                value: row.value)
        }
    }

    /// The pace axis the bars are drawn on, as plotted (``ActivityPaceMeasure/plotted(_:)``): it ends at the fastest
    /// effort and does not start at zero, so the bars end clearly apart; the slowest still has at least a fifth of the
    /// width. Efforts close together keep an axis of a tenth of the fastest figure, so a second doesn't look like much.
    static func plottedDomain(of rows: [ActivityBestEffortRow], measure: ActivityPaceMeasure) -> ClosedRange<Double> {
        let plotted = rows.map { measure.plotted($0.value) }
        guard let slowest = plotted.min(), let fastest = plotted.max() else { return 0...1 }
        let width = max((fastest - slowest) * 1.25, abs(fastest) * 0.1)
        return (fastest - width)...fastest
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
