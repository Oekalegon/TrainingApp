import Foundation
import TrainingCore

/// What the iPhone's form graph and form card show (IOS-102, see `docs/design/ios-redesign.md`): fitness,
/// fatigue and zone per day over a window around today.
///
/// The graph draws fitness as its line and the zones as bands that follow fatigue: since form is fitness minus
/// fatigue, a zone limit lies at fatigue plus that limit (``band(for:on:in:)``). Line and bands are drawn from
/// ``smoothed`` days, since a rest day or a hard one moves fatigue so much that daily bands are jagged; each day's
/// own fitness and zone are a circle (``markers``). Figures that are named or spoken are the daily ones (``days``).
/// It describes the metrics it was made from, and "today" is the day it was made on.
struct FormGraph: Equatable, Sendable {
    /// The graph's x-axis, from the start of its first day to the start of its last, whatever has figures.
    let window: ClosedRange<Date>
    /// Start of the day the graph was made on: where past turns into future.
    let today: Date
    /// The days of ``window`` that have figures, in day order. A day has none when the day before it isn't in
    /// the metrics, or when nothing was trained or planned up to it.
    let days: [FormGraphDay]
    /// What the line and the bands are drawn from: for each of ``days`` a weighted average of the fitness and
    /// fatigue of it and the ``smoothingDaysBefore`` days before it that have figures, and the zone of that average
    /// form. The day itself weighs most, and each day further back ``smoothingFade`` times the day after it. Nothing after a day
    /// counts, so the line up to today doesn't move with what is planned.
    let smoothed: [FormGraphDay]
    /// The days of ``window`` on which a week of the athlete's calendar begins: where the graph has its date lines.
    let weekStarts: [Date]
    /// The days that get a circle besides ``today``, as the starts of days; `nil` gives every day one.
    let circleDays: Set<Date>?
    /// Where the zones' limits lie.
    let zoneLimits: FormZoneLimits
    /// The athlete's time zone, whose days these are: dates are written in it.
    let timeZone: TimeZone
    /// A fitness the vertical range reaches at least, so that it doesn't shift from one window to the next: the
    /// highest of the year around the window (IOS-104). `nil` fits the range to the window alone.
    let fitnessPeak: Double?
    /// Whether the metrics held every day the graph is made from, from the first of
    /// ``metricsRange(for:calendar:)`` up to the day before the window's last. When `false`, days can be missing
    /// from ``days``, or ``smoothed`` can average fewer of them, because they aren't loaded rather than because
    /// there is nothing to show.
    let coversWindow: Bool

    /// How far the default window reaches back from today: with ``daysAfterToday``, eight weeks, about two months.
    static let daysBeforeToday = 35
    /// How far the default window reaches beyond today.
    static let daysAfterToday = 21
    /// How many days before a day ``smoothed`` averages with it: with 13, two weeks ending on the day.
    static let smoothingDaysBefore = 13
    /// A day's weight in that average as a part of the weight of the day after it. With two weeks, the day itself is
    /// then about a quarter of the average, and the older week a long, thin tail of about an eighth.
    static let smoothingFade = 0.75

    /// The least room above and below the fitness line, in load points.
    static let minimumHeadroom: Double = 10
    /// The room above and below the fitness line, as a part of the line's own height.
    static let headroomFraction = 0.15

    /// The drawn days up to and including ``today``.
    var past: [FormGraphDay] {
        smoothed.filter { $0.day <= today }
    }

    /// The drawn days from ``today`` on, whose bands are fainter. Today is in both halves, so that they have no gap there.
    var future: [FormGraphDay] {
        smoothed.filter { $0.day >= today }
    }

    /// The circles: today's, and those of ``circleDays``. Each stands at the day's own fitness, whatever the line
    /// and the bands average, and is coloured by the zone of the day's own form; the band under it can be another
    /// zone's.
    var markers: [FormGraphMarker] {
        days.compactMap { day in
            guard day.day == today || circleDays?.contains(day.day) != false else { return nil }
            return FormGraphMarker(day: day.day, value: day.fitness, zone: day.zone)
        }
    }

    /// Today's figures, for the dot and the form card; `nil` when today has none or lies outside ``window``.
    var todayFigures: FormGraphDay? {
        days.first { $0.day == today }
    }

    /// The vertical range: from zero to above ``fitnessPeak``, or above the fitness line and the daily circles where
    /// these reach higher. Fatigue and the bands don't widen it; they are clipped to it. Without either it is the
    /// room alone.
    var fitnessDomain: ClosedRange<Double> {
        let highest = max((smoothed.map(\.fitness) + markers.map(\.value)).max() ?? 0, fitnessPeak ?? 0)
        return 0...(highest + max(highest * Self.headroomFraction, Self.minimumHeadroom))
    }

    /// Where `zone`'s band lies on `day`, on the fitness axis: from fatigue plus the zone's lower limit to fatigue
    /// plus its upper one. The outermost zones reach to the edge of `domain`, or have no height when they lie beyond it.
    ///
    /// The limits are not clipped to `domain`; the plot clips the areas. Clipping them day by day would bend a limit
    /// that leaves the range between two days, and the fitness line could then run through another band than its own.
    /// Every zone has a range on every day, so that each band is one continuous area.
    func band(for zone: TSBZone, on day: FormGraphDay, in domain: ClosedRange<Double>) -> ClosedRange<Double> {
        let lowerLimit = zoneLimits.lowerLimit(of: zone).map { day.fatigue + $0 }
        let upperLimit = zoneLimits.upperLimit(of: zone).map { day.fatigue + $0 }
        let lower = lowerLimit ?? min(domain.lowerBound, upperLimit ?? domain.lowerBound)
        let upper = upperLimit ?? max(domain.upperBound, lower)
        return lower...max(lower, upper)
    }

    /// The window the graph shows around `today`: ``daysBeforeToday`` before it and ``daysAfterToday`` after it.
    static func window(around today: Date, calendar: Calendar) -> ClosedRange<Date> {
        let start = calendar.startOfDay(for: today)
        let first = day(-daysBeforeToday, from: start, calendar: calendar)
        return first...day(daysAfterToday, from: start, calendar: calendar)
    }

    /// The days whose metrics the graph of `window` is made from: a day shows the day before it, and the average
    /// of the window's first day reaches ``smoothingDaysBefore`` days further back.
    static func metricsRange(for window: ClosedRange<Date>, calendar: Calendar) -> ClosedRange<Date> {
        let first = calendar.startOfDay(for: window.lowerBound)
        let earliest = day(-smoothingDaysBefore - 1, from: first, calendar: calendar)
        return earliest...calendar.startOfDay(for: window.upperBound)
    }

    /// The graph of `window`.
    ///
    /// - Parameters:
    ///   - metrics: TrainingKit's daily metrics, in any order, covering ``metricsRange(for:calendar:)``.
    ///   - window: The days to show.
    ///   - today: Where past turns into future.
    ///   - calendar: The athlete's calendar.
    ///   - zoneLimits: Where the zones' limits lie.
    ///   - smoothingDaysBefore: How many earlier days ``smoothed`` averages with each; 0 draws the daily figures.
    ///   - circleDays: The starts of the days that get a circle besides today; `nil` for every day.
    ///   - fitnessPeak: A fitness the vertical range reaches at least.
    static func make(
        metrics: [FitnessMetrics], window: ClosedRange<Date>, asOf today: Date, calendar: Calendar,
        zoneLimits: FormZoneLimits = .standard, smoothingDaysBefore: Int = FormGraph.smoothingDaysBefore,
        circleDays: Set<Date>? = nil, fitnessPeak: Double? = nil
    ) -> FormGraph {
        let first = calendar.startOfDay(for: window.lowerBound)
        let last = calendar.startOfDay(for: window.upperBound)
        // The window and the days before it that the average reaches.
        let earliestDay = day(-smoothingDaysBefore, from: first, calendar: calendar)
        let earliest = day(-1, from: earliestDay, calendar: calendar)
        // Only the days that matter: the model can hold far more, and views make the graph as they draw.
        let metricsByDay = Dictionary(
            metrics.filter { $0.day >= earliest && $0.day <= last }
                .map { (calendar.startOfDay(for: $0.day), $0) },
            uniquingKeysWith: { first, _ in first }
        )

        // One entry per day, empty where the day has no figures, so that places count days.
        var figures: [FormGraphDay?] = []
        var coversWindow = true
        var previous = earliest
        var current = earliestDay
        while current <= last {
            // Fitness and fatigue are exactly zero only before the first load: an average that has seen one
            // fades but never gets back to zero. TrainingKit's cached series reaches back over such days.
            let before = metricsByDay[previous]
            if before == nil { coversWindow = false }
            if let before, before.ctl != 0 || before.atl != 0 {
                figures.append(FormGraphDay(
                    day: current, fitness: before.ctl, fatigue: before.atl,
                    zone: zoneLimits.zone(form: before.ctl - before.atl)
                ))
            } else {
                figures.append(nil)
            }
            previous = current
            current = day(1, from: current, calendar: calendar)
        }

        var weekStarts: [Date] = []
        var date = first
        while date <= last {
            if calendar.component(.weekday, from: date) == calendar.firstWeekday { weekStarts.append(date) }
            date = day(1, from: date, calendar: calendar)
        }

        var days: [FormGraphDay] = []
        var smoothed: [FormGraphDay] = []
        for index in smoothingDaysBefore..<figures.count {
            guard let own = figures[index] else { continue }
            days.append(own)
            var weights = 0.0, fitness = 0.0, fatigue = 0.0
            for age in 0...smoothingDaysBefore {
                guard let earlier = figures[index - age] else { continue }
                let weight = pow(smoothingFade, Double(age))
                weights += weight
                fitness += weight * earlier.fitness
                fatigue += weight * earlier.fatigue
            }
            fitness /= weights
            fatigue /= weights
            smoothed.append(FormGraphDay(
                day: own.day, fitness: fitness, fatigue: fatigue, zone: zoneLimits.zone(form: fitness - fatigue)
            ))
        }
        return FormGraph(
            window: first...last, today: calendar.startOfDay(for: today), days: days, smoothed: smoothed,
            weekStarts: weekStarts, circleDays: circleDays, zoneLimits: zoneLimits, timeZone: calendar.timeZone, fitnessPeak: fitnessPeak, coversWindow: coversWindow
        )
    }

    /// The start of the day `offset` days from the start of day `start`.
    private static func day(_ offset: Int, from start: Date, calendar: Calendar) -> Date {
        // Adding days to a date of the athlete's calendar always gives one.
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: start)!)
    }
}
