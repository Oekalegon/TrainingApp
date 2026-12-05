import Foundation
import TrainingCore

/// One day of the form graph (IOS-102): the figures the athlete starts the day with, which are the previous
/// day's end values.
///
/// TrainingKit computes a day's form from the day before (`tsb(d) = CTL(d-1) - ATL(d-1)`), so with these values
/// ``form`` is exactly the day's `FitnessMetrics.tsb` and ``zone`` the zone shown for that day. ``fitness`` and
/// ``fatigue`` can differ from the day's own end values shown elsewhere.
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

/// What the iPhone's form graph and form card show (IOS-102, see `docs/design/ios-redesign.md`): fitness,
/// fatigue and zone per day over a window around today.
///
/// The graph draws fitness as its line and the zones as bands that follow fatigue: since form is fitness minus
/// fatigue, a zone limit lies at fatigue plus that limit (``band(for:on:in:)``). A snapshot: it describes the
/// metrics it was made from, and "today" is the day it was made on.
struct FormGraph: Equatable, Sendable {
    /// The graph's x-axis, from the start of its first day to the start of its last, whatever has figures.
    let window: ClosedRange<Date>
    /// Start of the day the graph was made on: where past turns into future.
    let today: Date
    /// The days of ``window`` that have figures, in day order. A day has none when the day before it isn't in
    /// the metrics, or when nothing was trained or planned up to it.
    let days: [FormGraphDay]
    /// Where the zones' limits lie.
    let zoneLimits: FormZoneLimits

    /// How far the default window reaches back from today: five weeks.
    static let daysBeforeToday = 35
    /// How far the default window reaches beyond today: three weeks.
    static let daysAfterToday = 21

    /// The least room above and below the fitness line, in load points.
    static let minimumHeadroom: Double = 10
    /// The room above and below the fitness line, as a part of the line's own height.
    static let headroomFraction = 0.15

    /// The days up to and including ``today``.
    var past: [FormGraphDay] {
        days.filter { $0.day <= today }
    }

    /// The days from ``today`` on, drawn muted. Today is in both halves, so that the line has no gap there.
    var future: [FormGraphDay] {
        days.filter { $0.day >= today }
    }

    /// Today's figures, for the dot and the form card; `nil` when today has none or lies outside ``window``.
    var todayFigures: FormGraphDay? {
        days.first { $0.day == today }
    }

    /// The vertical range: the fitness line with room around it. Fatigue and the bands don't widen it; they are
    /// clipped to it. Without figures it is the room alone.
    var fitnessDomain: ClosedRange<Double> {
        let fitness = days.map(\.fitness)
        let lowest = fitness.min() ?? 0
        let highest = fitness.max() ?? 0
        let room = max((highest - lowest) * Self.headroomFraction, Self.minimumHeadroom)
        return (lowest - room)...(highest + room)
    }

    /// Where `zone`'s band lies on `day`, on the fitness axis: from fatigue plus the zone's lower limit to fatigue
    /// plus its upper one, clipped to `domain`. The outermost zones reach to the domain's edge.
    ///
    /// Every zone has a range on every day, so that each band is one continuous area; where the zone lies outside
    /// `domain` the range has no height, at the edge it lies beyond.
    func band(for zone: TSBZone, on day: FormGraphDay, in domain: ClosedRange<Double>) -> ClosedRange<Double> {
        func clipped(_ limit: Double?, else edge: Double) -> Double {
            guard let limit else { return edge }
            return min(max(day.fatigue + limit, domain.lowerBound), domain.upperBound)
        }
        let lower = clipped(zoneLimits.lowerLimit(of: zone), else: domain.lowerBound)
        let upper = clipped(zoneLimits.upperLimit(of: zone), else: domain.upperBound)
        return lower...max(lower, upper)
    }

    /// The window the graph shows around `today`: ``daysBeforeToday`` before it and ``daysAfterToday`` after it.
    static func window(around today: Date, calendar: Calendar) -> ClosedRange<Date> {
        let start = calendar.startOfDay(for: today)
        let first = day(-daysBeforeToday, from: start, calendar: calendar)
        return first...day(daysAfterToday, from: start, calendar: calendar)
    }

    /// The start of the day before `window`'s first: the earliest day the metrics for that window must hold.
    static func firstMetricsDay(for window: ClosedRange<Date>, calendar: Calendar) -> Date {
        day(-1, from: calendar.startOfDay(for: window.lowerBound), calendar: calendar)
    }

    /// The graph of `window`.
    ///
    /// - Parameters:
    ///   - metrics: TrainingKit's daily metrics, in any order, from ``firstMetricsDay(for:calendar:)`` on.
    ///   - window: The days to show.
    ///   - today: Where past turns into future.
    ///   - calendar: The athlete's calendar.
    ///   - guardrails: Where the zones' limits come from.
    static func make(
        metrics: [FitnessMetrics], window: ClosedRange<Date>, asOf today: Date, calendar: Calendar,
        guardrails: PlanGuardrails = PlanGuardrails()
    ) -> FormGraph {
        let first = calendar.startOfDay(for: window.lowerBound)
        let last = calendar.startOfDay(for: window.upperBound)
        let limits = FormZoneLimits(guardrails: guardrails)
        let metricsByDay = Dictionary(
            metrics.map { (calendar.startOfDay(for: $0.day), $0) }, uniquingKeysWith: { first, _ in first }
        )

        var days: [FormGraphDay] = []
        var previous = firstMetricsDay(for: window, calendar: calendar)
        var current = first
        while current <= last {
            // Fitness and fatigue are exactly zero only before the first load: an average that has seen one
            // fades but never gets back to zero. TrainingKit's cached series reaches back over such days.
            if let before = metricsByDay[previous], before.ctl != 0 || before.atl != 0 {
                days.append(FormGraphDay(
                    day: current, fitness: before.ctl, fatigue: before.atl, zone: limits.zone(form: before.ctl - before.atl)
                ))
            }
            previous = current
            current = day(1, from: current, calendar: calendar)
        }
        return FormGraph(window: first...last, today: calendar.startOfDay(for: today), days: days, zoneLimits: limits)
    }

    /// The start of the day `offset` days from the start of day `start`.
    private static func day(_ offset: Int, from start: Date, calendar: Calendar) -> Date {
        // Adding days to a date of the athlete's calendar always gives one.
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: start)!)
    }
}
