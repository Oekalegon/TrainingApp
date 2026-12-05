import Foundation
import TrainingCore

/// What ``FormGraphView`` draws, worked out from the days (IOS-103).
extension FormGraph {
    /// Longer than any day, daylight saving included, and shorter than two.
    private static let longestDay: TimeInterval = 36 * 60 * 60

    /// A crossing this close to a day, as a share of the way to the next, is that day: form is a subtraction of two
    /// averages and can miss a limit by a hair, which would leave a part of no length.
    private static let leastShare = 1e-9

    /// Half a day: a day's circle lies in the middle of its day, which reaches this far to either side.
    private static let halfDay: TimeInterval = 12 * 60 * 60

    /// How close to "Today" a date label may come, as a share of the window: about both labels' half widths.
    private static let todayLabelRoom = 0.14

    /// How close to the window's ends the middle of a label comes, as a share of it: the view keeps labels inside
    /// the graph, which brings one near an end closer to its neighbour.
    private static let labelInset = 0.06

    /// How close two date labels may come, as a share of the window: more than a week of the default window, so
    /// that there every other week is dated.
    private static let dateLabelRoom = 0.2

    /// The same for dates with a year, which are about half as wide again.
    private static let yearLabelRoom = 0.3

    /// How many circles before today, and how many after it, VoiceOver names.
    private static let spokenCircles = 3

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

    /// The fade of `zone`'s band: Risk fades out downwards and Detraining upwards, since neither has an end.
    ///
    /// It is one for the whole graph, so that past and future fade alike. The colour is full where the zone's limit
    /// reaches farthest towards the other zones' side of the plot (Risk's highest, Detraining's lowest), so that
    /// the fade spans all that shows of the band. `nil` for the other zones, without figures, and for a band
    /// that lies wholly beyond the vertical range.
    ///
    /// - Parameter domain: The vertical range, usually ``fitnessDomain``.
    func bandFade(of zone: TSBZone, in domain: ClosedRange<Double>) -> FormGraphBandFade? {
        let limit: Double?
        let fatigue: Double?
        let clear: Double
        switch zone {
        case .injuryRisk:
            (limit, fatigue, clear) = (zoneLimits.upperLimit(of: zone), smoothed.map(\.fatigue).max(), domain.lowerBound)
        case .detraining:
            (limit, fatigue, clear) = (zoneLimits.lowerLimit(of: zone), smoothed.map(\.fatigue).min(), domain.upperBound)
        default:
            return nil
        }
        let height = domain.upperBound - domain.lowerBound
        guard let limit, let fatigue, height > 0 else { return nil }
        let solid = min(max(fatigue + limit, domain.lowerBound), domain.upperBound)
        guard solid != clear else { return nil }
        func fromTop(_ value: Double) -> Double { (domain.upperBound - value) / height }
        return FormGraphBandFade(solid: fromTop(solid), clear: fromTop(clear))
    }

    /// The fitness line in parts of one zone each, changing where the zone changes.
    ///
    /// Between two days fitness and fatigue run straight, as the line and the bands are drawn, so form does too: a
    /// part ends where form crosses a limit, which is where the line crosses into the next band.
    var lineParts: [FormGraphLinePart] {
        var parts: [FormGraphLinePart] = []
        let limits = TSBZone.allCases.compactMap { zoneLimits.lowerLimit(of: $0) }
        for run in Self.runs(of: smoothed) {
            var isNewRun = true
            for (from, to) in zip(run, run.dropFirst()) {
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
                    if !isNewRun, let last = parts.last, last.zone == zone {
                        parts[parts.count - 1] = FormGraphLinePart(
                            id: last.id, zone: zone, points: last.points + [point(end)]
                        )
                    } else {
                        parts.append(FormGraphLinePart(
                            id: parts.count, zone: zone, points: [point(start), point(end)]
                        ))
                    }
                    isNewRun = false
                }
            }
        }
        return parts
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
        let start = max(period.lowerBound.addingTimeInterval(-Self.halfDay), window.lowerBound)
        let end = min(period.upperBound.addingTimeInterval(Self.halfDay), window.upperBound)
        return start < end ? start...end : nil
    }

    /// A date as the graph writes it below itself, such as "1 Nov", with its year when ``showsYears``.
    func axisText(_ date: Date, locale: Locale = .current) -> String {
        let style = Date.FormatStyle(locale: locale, timeZone: timeZone).day().month(.abbreviated)
        return date.formatted(showsYears && !isInThisYear(date) ? style.year() : style)
    }

    /// Whether dates below the graph carry a year: on a window away from today that reaches into another year. The
    /// window around today needs none, also over the new year.
    var showsYears: Bool {
        position(of: today) == nil && !(isInThisYear(window.lowerBound) && isInThisYear(window.upperBound))
    }

    private func isInThisYear(_ date: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.isDate(date, equalTo: today, toGranularity: .year)
    }

    /// The dashed date lines: one where each week begins, between its first day and the day before, as the marked
    /// period begins. None on the window's edge or outside it.
    var dateLines: [FormGraphDateLine] {
        weekStarts.compactMap { day in
            let date = day.addingTimeInterval(-Self.halfDay)
            return date > window.lowerBound ? FormGraphDateLine(day: day, date: date) : nil
        }
    }

    /// The date lines whose date is written below them. Dates keep apart from each other and from "Today", counted
    /// outwards from it, or without today from the window's start. With large text there is no room beside "Today",
    /// so none is written; without today every other one of those is.
    ///
    /// - Parameter isLargeText: Whether the text is larger than a week of a month's graph is wide.
    func labeledDateLines(isLargeText: Bool) -> [FormGraphDateLine] {
        /// Where the label of what lies at `position` has its middle.
        func labelPosition(_ position: Double) -> Double {
            min(max(position, Self.labelInset), 1 - Self.labelInset)
        }
        /// Those of `lines`, in their order, that keep their distance from the one kept before.
        func spaced(_ lines: [FormGraphDateLine]) -> [FormGraphDateLine] {
            let room = showsYears ? Self.yearLabelRoom : Self.dateLabelRoom
            var kept: [FormGraphDateLine] = []
            var last: Double?
            for line in lines {
                guard let position = position(of: line.date).map(labelPosition) else { continue }
                if let last, abs(position - last) < room { continue }
                kept.append(line)
                last = position
            }
            return kept
        }
        guard let today = position(of: today).map(labelPosition) else {
            let lines = spaced(dateLines)
            return isLargeText ? lines.enumerated().filter { $0.offset % 2 == 0 }.map(\.element) : lines
        }
        guard !isLargeText else { return [] }
        let clearOfToday = dateLines.filter { line in
            position(of: line.date).map { abs(labelPosition($0) - today) >= Self.todayLabelRoom } ?? false
        }
        let earlier = clearOfToday.filter { $0.date < self.today }
        let later = clearOfToday.filter { $0.date > self.today }
        return spaced(earlier.reversed()).reversed() + spaced(later)
    }

    /// What VoiceOver says for the graph: its days, then fitness and zone today and at the last day with figures,
    /// and the zones of the circles nearest today, since line and circles show zones by colour alone. The figures
    /// are the days' own, not the averages the line draws. That there are no figures is only said once the days are
    /// known to be loaded (``coversWindow``).
    func spokenSummary(locale: Locale = .current) -> String {
        let style = Date.FormatStyle(locale: locale, timeZone: timeZone).day().month(.wide)
        // The year is said of a date that isn't in this one.
        func spoken(_ date: Date) -> String {
            date.formatted(isInThisYear(date) ? style : style.year())
        }
        var text = "From \(spoken(window.lowerBound)) to \(spoken(window.upperBound))."
        func figures(_ day: FormGraphDay) -> String {
            let fitness = day.fitness.formatted(.number.precision(.fractionLength(0)).locale(locale))
            return "fitness \(fitness), in the \(day.zone.label) zone"
        }
        if let today = todayFigures {
            text += " Today \(figures(today))."
        }
        if let last = days.last, last.day != today {
            text += " On \(spoken(last.day)) \(figures(last))."
        } else if days.isEmpty && coversWindow {
            text += " No figures."
        }
        if circleDays != nil {
            func zones(_ markers: [FormGraphMarker]) -> String {
                markers.map { "\(spoken($0.day)) \($0.zone.label)" }.joined(separator: ", ")
            }
            let earlier = markers.filter { $0.day < today }.suffix(Self.spokenCircles)
            let later = markers.filter { $0.day > today }.prefix(Self.spokenCircles)
            if !earlier.isEmpty { text += " Form on earlier training days: \(zones(Array(earlier)))." }
            if !later.isEmpty { text += " Expected on planned days: \(zones(Array(later)))." }
        }
        return text
    }
}
