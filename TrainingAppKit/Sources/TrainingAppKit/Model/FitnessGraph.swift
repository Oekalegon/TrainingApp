import Foundation
import TrainingCore

/// What the Mac calendar's load and form graph shows (MAC-101): the days of the calendar's grid.
struct FitnessGraph: Equatable, Sendable {
    /// The days of the grid, the charts' x-axis: so they line up with the calendar whatever has figures.
    let days: ClosedRange<Date>
    /// One entry per day with figures, in day order; from today on they are projected from the plans.
    /// Days before the first workout have none.
    let metrics: [FitnessMetrics]
    let loads: DailyLoadSplit
    let races: [Race]
    /// The week containing today, shaded; `nil` when the grid doesn't show it.
    let currentWeek: ClosedRange<Date>?
    /// The day of the earliest plan done but not uploaded: the figures lack its workout from then on.
    /// It can lie before the grid.
    let incompleteFrom: Date?
    /// How many plans were done and not uploaded.
    let notUploadedCount: Int
    /// Whether this device has any completed workout around the shown days. Without one the figures come
    /// from the plans alone.
    let hasHistory: Bool

    /// Today's figures, or the last day's when the grid is all past; `nil` when it is all to come.
    func current(asOf today: Date) -> FitnessMetrics? {
        metrics.last { $0.day <= today }
    }

    /// The part of the grid that is incomplete, for shading; `nil` when nothing is.
    var incompleteRange: ClosedRange<Date>? {
        guard let incompleteFrom, incompleteFrom <= days.upperBound else { return nil }
        return max(incompleteFrom, days.lowerBound)...days.upperBound
    }
}
