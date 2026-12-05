import Foundation
import TrainingCore

/// What ``FormGraphView`` draws, worked out from the days (IOS-103).
extension FormGraph {
    /// Longer than any day, daylight saving included, and shorter than two.
    private static let longestDay: TimeInterval = 36 * 60 * 60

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

    /// What VoiceOver says for the graph: its days, and today's fitness and zone, since the line shows the zone by
    /// colour.
    func spokenSummary(locale: Locale = .current) -> String {
        let style = Date.FormatStyle(locale: locale, timeZone: timeZone).day().month(.wide)
        var text = "From \(window.lowerBound.formatted(style)) to \(window.upperBound.formatted(style))."
        if let today = todayFigures {
            let fitness = today.fitness.formatted(.number.precision(.fractionLength(0)).locale(locale))
            text += " Today fitness \(fitness), in the \(today.zone.label) zone."
        } else if days.isEmpty {
            text += " No figures."
        }
        return text
    }
}
