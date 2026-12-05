import Foundation
import TrainingCore

/// What ``FormGraphView`` draws, worked out from the days (IOS-103).
extension FormGraph {
    /// Longer than any day, daylight saving included, and shorter than two.
    private static let longestDay: TimeInterval = 36 * 60 * 60

    /// A crossing this close to a day, as a share of the way to the next, is that day: form is a subtraction of two
    /// averages and can miss a limit by a hair, which would leave a part of no length.
    private static let leastShare = 1e-9

    /// `days` as unbroken stretches: a missing day ends one, so that nothing is drawn across it.
    static func runs(of days: [FormGraphDay]) -> [[FormGraphDay]] {
        var runs: [[FormGraphDay]] = []
        for day in days {
            if let previous = runs.last?.last, day.day.timeIntervalSince(previous.day) < longestDay {
                runs[runs.count - 1].append(day)
            } else {
                runs.append([day])
            }
        }
        return runs
    }

    /// The zone bands as points of areas: for the past and for what is to come, each unbroken stretch of days and
    /// each zone. Today is in both, so that the areas meet there.
    ///
    /// - Parameter domain: The vertical range, usually ``fitnessDomain``.
    func bandPoints(in domain: ClosedRange<Double>) -> [FormGraphBandPoint] {
        var points: [FormGraphBandPoint] = []
        for (days, isFuture) in [(past, false), (future, true)] {
            for (index, run) in Self.runs(of: days).enumerated() {
                for zone in TSBZone.allCases {
                    let series = "\(isFuture ? "future" : "past") \(index) \(zone.label)"
                    for day in run {
                        points.append(FormGraphBandPoint(
                            series: series, zone: zone, day: day.day, range: band(for: zone, on: day, in: domain),
                            isFuture: isFuture
                        ))
                    }
                }
            }
        }
        return points
    }

    /// The fitness line in parts of one zone each, changing where the zone changes.
    ///
    /// Between two days fitness and fatigue run straight, as the line and the bands are drawn, so form does too: a
    /// part ends where form crosses a limit, which is where the line crosses into the next band.
    var lineParts: [FormGraphLinePart] {
        var parts: [FormGraphLinePart] = []
        let limits = TSBZone.allCases.compactMap { zoneLimits.lowerLimit(of: $0) }
        for run in Self.runs(of: days) {
            var isNewRun = true
            for (from, to) in zip(run, run.dropFirst()) {
                let isFuture = from.day >= today
                let change = to.form - from.form
                let crossings = limits
                    .filter { (from.form - $0) * (to.form - $0) < 0 }
                    .map { ($0 - from.form) / change }
                    .filter { $0 > Self.leastShare && $0 < 1 - Self.leastShare }
                    .sorted()
                let stops = [0] + crossings + [1]
                for (start, end) in zip(stops, stops.dropFirst()) {
                    func point(_ share: Double) -> FormGraphLinePart.Point {
                        FormGraphLinePart.Point(
                            date: from.day.addingTimeInterval(to.day.timeIntervalSince(from.day) * share),
                            fitness: from.fitness + (to.fitness - from.fitness) * share
                        )
                    }
                    let zone = zoneLimits.zone(form: from.form + change * (start + end) / 2)
                    if !isNewRun, let last = parts.last, last.zone == zone, last.isFuture == isFuture {
                        parts[parts.count - 1] = FormGraphLinePart(
                            id: last.id, zone: zone, isFuture: isFuture, points: last.points + [point(end)]
                        )
                    } else {
                        parts.append(FormGraphLinePart(
                            id: parts.count, zone: zone, isFuture: isFuture, points: [point(start), point(end)]
                        ))
                    }
                    isNewRun = false
                }
            }
        }
        return parts
    }

    /// The days with no neighbour, drawn as dots: one day makes no line.
    var loneDays: [FormGraphDay] {
        Self.runs(of: days).filter { $0.count == 1 }.flatMap { $0 }
    }

    /// Where `date` lies along the window, from 0 at its start to 1 at its end; `nil` outside it.
    func position(of date: Date) -> Double? {
        let length = window.upperBound.timeIntervalSince(window.lowerBound)
        guard length > 0, window.contains(date) else { return nil }
        return date.timeIntervalSince(window.lowerBound) / length
    }

    /// The stretch of the x-axis to mark for the days of `period`, from its first day to its last: half a day to
    /// either side of their points, as far as the window reaches. `nil` when the period lies outside it.
    func highlight(of period: ClosedRange<Date>) -> ClosedRange<Date>? {
        let halfDay: TimeInterval = 12 * 60 * 60
        let start = max(period.lowerBound.addingTimeInterval(-halfDay), window.lowerBound)
        let end = min(period.upperBound.addingTimeInterval(halfDay), window.upperBound)
        return start < end ? start...end : nil
    }

    /// A date as the graph writes it below itself, such as "1 Nov".
    func axisText(_ date: Date, locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).day().month(.abbreviated))
    }

    /// Which of the window's two dates are written below the graph. One gives way when today's label comes close to
    /// it, and with large text both give way to it.
    ///
    /// - Parameter isLargeText: Whether the text is larger than the three labels have room for.
    func endDates(isLargeText: Bool) -> (showsFirst: Bool, showsLast: Bool) {
        guard let today = position(of: today) else { return (true, true) }
        guard !isLargeText else { return (false, false) }
        return (today > 0.22, today < 0.78)
    }

    /// What VoiceOver says for the graph: its days, then fitness and zone today and at the last day with figures,
    /// since the line shows the zone by colour. That there are no figures is only said once the days are known to be
    /// loaded (``coversWindow``).
    func spokenSummary(locale: Locale = .current) -> String {
        let style = Date.FormatStyle(locale: locale, timeZone: timeZone).day().month(.wide)
        var text = "From \(window.lowerBound.formatted(style)) to \(window.upperBound.formatted(style))."
        func figures(_ day: FormGraphDay) -> String {
            let fitness = day.fitness.formatted(.number.precision(.fractionLength(0)).locale(locale))
            return "fitness \(fitness), in the \(day.zone.label) zone"
        }
        if let today = todayFigures {
            text += " Today \(figures(today))."
        }
        if let last = days.last, last.day != today {
            text += " On \(last.day.formatted(style)) \(figures(last))."
        } else if days.isEmpty && coversWindow {
            text += " No figures."
        }
        return text
    }
}
