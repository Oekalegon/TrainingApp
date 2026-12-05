import Foundation
import TrainingCore

/// One day of the form graph (IOS-102): the figures the athlete starts the day with, which are the previous
/// day's end values.
///
/// TrainingKit computes a day's form from the day before (`tsb(d) = CTL(d-1) - ATL(d-1)`), so with these values
/// ``form`` is exactly the day's `FitnessMetrics.tsb` and ``zone`` the zone shown for that day. ``fitness`` and
/// ``fatigue`` can differ from the day's own end values shown elsewhere.
///
/// ``FormGraph/smoothed`` holds entries of this type too: their figures are the weighted averages of such days.
struct FormGraphDay: Equatable, Sendable, Identifiable {
    /// Start of the day, in the athlete's time zone.
    let day: Date
    /// The previous day's fitness (CTL).
    let fitness: Double
    /// The previous day's fatigue (ATL).
    let fatigue: Double
    /// The zone ``form`` is in.
    let zone: TSBZone

    /// Form (TSB): ``fitness`` minus ``fatigue``.
    var form: Double { fitness - fatigue }

    var id: Date { day }
}
