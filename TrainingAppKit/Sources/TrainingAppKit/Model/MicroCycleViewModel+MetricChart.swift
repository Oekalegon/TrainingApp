import Foundation
import TrainingCore

/// The chart data behind the sheet the form card opens (IOS-108).
extension MicroCycleViewModel {
    /// What ``MetricDetailView`` draws first for the micro-cycle starting `periodStart`: the three-period window around
    /// it, the daily-load split and the races, with the whole micro-cycle as the subject. The view then fetches its own,
    /// wider buffer, so this only has to be right for the first frame.
    ///
    /// - Parameter today: The day the planned side of the daily-load split starts on.
    func metricChartContext(for periodStart: Date, asOf today: Date = .now) -> MetricChartContext {
        MetricChartContext(
            metrics: chartMetrics(for: periodStart),
            dailyLoadSplit: dailyLoadSplit(for: periodStart, asOf: today),
            races: chartRaces(for: periodStart),
            subject: .period(displayedPeriodRange(for: periodStart)),
            calendar: athleteCalendar
        )
    }
}
