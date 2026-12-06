import Foundation
import TrainingCore

/// What the week screen (IOS-107, `docs/design/ios-redesign.md`) shows below its title, besides the form card.
extension MicroCycleViewModel {
    /// A day of the workouts list: one with something to show.
    struct WorkoutDay: Identifiable {
        let date: Date
        /// Completed activities, in start-time order.
        let activities: [Activity]
        /// Plans not matched to a completed activity — see ``pendingPlans(on:)``.
        let plans: [PlannedActivity]
        /// Races, most important first.
        let races: [Race]

        var id: Date { date }
    }

    /// The days of the period starting `periodStart` that have an activity, an unmatched plan or a race, in date
    /// order. Days with nothing get no header in the list.
    func workoutDays(for periodStart: Date) -> [WorkoutDay] {
        period(startingAt: periodStart).days(calendar: calendar).compactMap { date in
            let day = WorkoutDay(
                date: date, activities: activities(on: date), plans: pendingPlans(on: date), races: races(on: date)
            )
            return day.activities.isEmpty && day.plans.isEmpty && day.races.isEmpty ? nil : day
        }
    }

    /// Whether every day of `period` has been loaded, so that an empty list or zero totals mean there is nothing.
    /// The model holds metrics for every day it has loaded, so a missing one means the period isn't in it.
    func isLoaded(_ period: DisplayPeriod) -> Bool {
        let days = period.start...period.lastDay(calendar: calendar)
        return model.metrics.lazy.filter { days.contains($0.day) }.count >= period.lengthInDays
    }

    /// The day the add button's sheet opens on: today, or the first day of a displayed period that is still to come.
    /// Nothing can be planned in the past, so a past period adds on today too.
    func addEntryDate(asOf today: Date = .now) -> Date {
        max(calendar.startOfDay(for: today), displayedPeriodStart)
    }
}
