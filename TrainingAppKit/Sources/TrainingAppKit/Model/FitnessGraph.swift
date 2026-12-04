import Foundation
import TrainingCore

/// What the Mac calendar's load and form graph shows (MAC-101): the days of the calendar's grid, with two
/// weeks before and after.
struct FitnessGraph: Equatable, Sendable {
    /// The graph's days, its x-axis whatever has figures.
    let days: ClosedRange<Date>
    /// The day the graph was made on: where measured turns into projected. Everything on the graph takes
    /// "today" from here, so its parts agree also after midnight, until the next load.
    let today: Date
    /// One entry per day with figures, in day order; from today on they are projected from the plans.
    /// Days before the first workout have none.
    let metrics: [FitnessMetrics]
    let loads: DailyLoadSplit
    let races: [Race]
    /// The week containing today, shaded; `nil` when the graph doesn't reach it.
    let currentWeek: ClosedRange<Date>?
    /// The day of the earliest plan done but not uploaded: the figures lack its workout from then on.
    /// It can lie before ``days``.
    let incompleteFrom: Date?
    /// How many plans were done and not uploaded.
    let notUploadedCount: Int
    /// Whether this device has any completed workout around ``days``. Without one the figures come
    /// from the plans alone.
    let hasHistory: Bool

    /// Today's figures, or the last day's when the graph is all past; `nil` when it is all to come.
    var current: FitnessMetrics? {
        metrics.last { $0.day <= today }
    }

    /// The first day of each week in ``days``: the x-axis marks, in step with the calendar's rows.
    let weekStarts: [Date]

    /// The top of the daily load's axis, a tenth above the highest bar. Load has an axis of its own: one long
    /// day would otherwise flatten the fitness and fatigue lines.
    var loadTop: Double {
        Self.top(of: (loads.actual + loads.planned).map(\.load))
    }

    /// The top of the axis of fitness and fatigue, a tenth above the highest of them.
    var trainingTop: Double {
        Self.top(of: metrics.flatMap { [$0.ctl, $0.atl] })
    }

    /// The axis of the form chart: at least the zones' own range, wider when form goes beyond it.
    var formDomain: ClosedRange<Double> {
        let values = metrics.map(\.tsb)
        let zones = TSBZoneBand.domain
        return min(zones.lowerBound, (values.min() ?? 0) - 5)...max(zones.upperBound, (values.max() ?? 0) + 5)
    }

    /// The axis of the monotony graph: to 3 at least, so every zone shows, and to 6 at most. A week of
    /// nearly equal days can reach far higher, and would flatten all the others.
    var monotonyTop: Double {
        let highest = metrics.map(\.monotony).filter(\.isFinite).max() ?? 0
        return min(max(highest * 1.1, 3), 6)
    }

    /// One day on the monotony graph.
    struct MonotonyPoint: Hashable, Sendable {
        let day: Date
        let monotony: Double
        let isProjected: Bool
        /// Points of one run join into a line; a day without a figure ends the run.
        let run: Int
    }

    /// The days that have a monotony, up to ``today`` and from it on; today is in both, so the lines meet.
    /// A week of rest, or of equal days, has none.
    var monotonyPoints: [MonotonyPoint] {
        let split = FitnessMetricsSplit.pastAndFuture(metrics, today: today)
        var points: [MonotonyPoint] = []
        var run = 0
        for (days, isProjected) in [(split.past, false), (split.future, true)] {
            run += 1
            for day in days {
                if day.monotony.isFinite {
                    points.append(MonotonyPoint(day: day.day, monotony: day.monotony, isProjected: isProjected, run: run))
                } else {
                    run += 1
                }
            }
        }
        return points
    }

    /// The points that are alone in their run, drawn as dots: one point makes no line.
    static func lonePoints(in points: [MonotonyPoint]) -> [MonotonyPoint] {
        let counts = Dictionary(points.map { ($0.run, 1) }, uniquingKeysWith: +)
        return points.filter { counts[$0.run] == 1 }
    }

    /// Never flat: an axis needs a height also without figures.
    private static func top(of values: [Double]) -> Double {
        max(values.max() ?? 0, 10) * 1.1
    }

    /// The part of the graph that is incomplete, for shading; `nil` when nothing is.
    var incompleteRange: ClosedRange<Date>? {
        guard let incompleteFrom, incompleteFrom <= days.upperBound else { return nil }
        return max(incompleteFrom, days.lowerBound)...days.upperBound
    }
}
