import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("FormGraph drawing (IOS-103)")
struct FormGraphDrawingTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private let locale = Locale(identifier: "en_GB")

    /// The start of the day `offset` days from 1 June 2026.
    private func day(_ offset: Int) -> Date {
        let first = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1))!
        return calendar.date(byAdding: .day, value: offset, to: first)!
    }

    /// A graph from day 1, drawn without smoothing, whose days have these forms, at fitness 50 and up by one a day. `nil` leaves a day out.
    private func graph(forms: [Double?], today: Int, window: Int? = nil) -> FormGraph {
        let metrics = forms.enumerated().compactMap { index, form in
            form.map {
                FitnessMetrics(
                    day: day(index), load: 0, ctl: 50 + Double(index), atl: 50 + Double(index) - $0, tsb: 0,
                    monotony: .nan, strain: .nan, isProjected: false, isWarmingUp: false
                )
            }
        }
        return FormGraph.make(
            metrics: metrics, window: day(1)...day(window ?? forms.count), asOf: day(today), calendar: calendar,
            smoothingDaysBefore: 0
        )
    }

    @Test("days in one zone make one part")
    func oneZone() {
        let parts = graph(forms: [-5, -4, -3], today: 10).lineParts

        #expect(parts.map(\.zone) == [.recovery])
        #expect(parts.first?.points.map(\.fitness) == [50, 51, 52])
    }

    @Test("a part ends where form crosses a limit, between the two days")
    func zoneChange() throws {
        // From -15 to -5 crosses -10 halfway.
        let parts = graph(forms: [-15, -5], today: 10).lineParts

        #expect(parts.map(\.zone) == [.training, .recovery])
        let change = try #require(parts.first?.points.last)
        #expect(change == parts.last?.points.first)
        #expect(change.date == day(1).addingTimeInterval(12 * 3600))
        #expect(change.fitness == 50.5)
    }

    @Test("a jump over several zones passes through each, falling as well as rising")
    func severalZones() {
        #expect(graph(forms: [-40, 30], today: 10).lineParts.map(\.zone) == TSBZone.allCases)
        #expect(graph(forms: [30, -40], today: 10).lineParts.map(\.zone) == TSBZone.allCases.reversed())
    }

    @Test("a day on a limit ends one part and starts the next without an empty one")
    func dayOnALimit() {
        let parts = graph(forms: [-15, -10, -5], today: 10).lineParts

        #expect(parts.map(\.zone) == [.training, .recovery])
        #expect(parts.map(\.points.count) == [2, 2])
    }

    @Test("a form a hair from a limit makes no part of no length")
    func hairFromALimit() {
        let parts = graph(forms: [-10.000000000000007, -5], today: 10).lineParts

        #expect(parts.map(\.zone) == [.recovery])
        #expect(parts.first?.points.count == 2)
    }

    @Test("the line runs on through today in one part while the zone stays")
    func throughToday() {
        let parts = graph(forms: [-5, -5, -5, -5], today: 2).lineParts

        #expect(parts.map(\.points.count) == [4])
    }

    @Test("a missing day breaks the line, and a day alone is only a circle")
    func gaps() {
        let result = graph(forms: [-5, -5, nil, -5, nil, -5, -5], today: 20)

        #expect(FormGraph.runs(of: result.days).map(\.count) == [2, 1, 2])
        #expect(result.lineParts.map { $0.points.count } == [2, 2])
        #expect(result.markers.map(\.day).contains(day(4)))
    }

    @Test("a day of 25 hours doesn't break the line")
    func clockChange() {
        // 25 October 2026 is 146 days after 1 June.
        let metrics = (144...148).map {
            FitnessMetrics(
                day: day($0), load: 0, ctl: 50, atl: 55, tsb: 0, monotony: .nan, strain: .nan,
                isProjected: false, isWarmingUp: false
            )
        }
        let result = FormGraph.make(metrics: metrics, window: day(145)...day(149), asOf: day(146), calendar: calendar)

        #expect(FormGraph.runs(of: result.days).count == 1)
    }

    @Test("the line lies in the band of its own zone along every part, also while fatigue jumps")
    func lineStaysInItsBand() throws {
        let result = graph(forms: [-45, 28, -22, 3, 40, -33], today: 3)
        let domain = result.fitnessDomain

        let segments = result.lineParts.flatMap { part in
            zip(part.points, part.points.dropFirst()).map { (zone: part.zone, from: $0, to: $1) }
        }
        #expect(segments.count > result.lineParts.count)
        for segment in segments {
            let middle = segment.from.date.addingTimeInterval(segment.to.date.timeIntervalSince(segment.from.date) / 2)
            let fitness = (segment.from.fitness + segment.to.fitness) / 2
            let index = try #require(result.days.lastIndex { $0.day <= middle })
            let from = result.days[index], to = result.days[index + 1]
            let share = middle.timeIntervalSince(from.day) / to.day.timeIntervalSince(from.day)
            let start = result.band(for: segment.zone, on: from, in: domain)
            let end = result.band(for: segment.zone, on: to, in: domain)
            #expect(fitness >= start.lowerBound + (end.lowerBound - start.lowerBound) * share - 0.001)
            #expect(fitness <= start.upperBound + (end.upperBound - start.upperBound) * share + 0.001)
        }
    }

    @Test("the line and the bands follow the smoothed days")
    func smoothedDrawing() {
        // One day deep in the Risk zone among days of Recovery.
        let metrics = (-9...14).map {
            FitnessMetrics(
                day: day($0), load: 0, ctl: 50, atl: $0 == 7 ? 85 : 50, tsb: 0,
                monotony: .nan, strain: .nan, isProjected: false, isWarmingUp: false
            )
        }
        let result = FormGraph.make(metrics: metrics, window: day(5)...day(11), asOf: day(8), calendar: calendar)

        #expect(result.lineParts.map(\.zone) == [.recovery])
        let fatigues = Set(result.bandPoints(in: result.fitnessDomain).filter { $0.zone == .recovery }
            .map { $0.range.lowerBound + 10 })
        #expect(fatigues == Set(result.smoothed.map(\.fatigue)))
        #expect(result.markers.first { $0.day == day(8) }?.zone == .injuryRisk)
    }

    @Test("each zone has an area per unbroken stretch, past and future, meeting at today")
    func bandAreas() {
        let result = graph(forms: [-5, -5, nil, -5, -5], today: 4)

        let points = result.bandPoints(in: result.fitnessDomain)

        // Past: the stretches of days 1 and 3 to 4; future: 4 to 5.
        #expect(Set(points.map(\.series)).count == 3 * TSBZone.allCases.count)
        #expect(points.count == 5 * TSBZone.allCases.count)
        #expect(Set(points.map(\.id)).count == points.count)
        #expect(points.filter { $0.day == day(4) }.map(\.isFuture).filter { $0 }.count == TSBZone.allCases.count)
    }

    @Test("the marked period reaches half a day around its days, within the window")
    func highlight() {
        let result = graph(forms: Array(repeating: -5, count: 20), today: 10)
        let halfDay: TimeInterval = 12 * 3600

        #expect(result.highlight(of: day(5)...day(11))
            == day(5).addingTimeInterval(-halfDay)...day(11).addingTimeInterval(halfDay))
        #expect(result.highlight(of: day(-3)...day(3)) == day(1)...day(3).addingTimeInterval(halfDay))
        #expect(result.highlight(of: day(30)...day(36)) == nil)
    }

    @Test("positions run from the window's start to its end")
    func positions() {
        let result = graph(forms: Array(repeating: -5, count: 11), today: 6)

        #expect(result.position(of: day(1)) == 0)
        #expect(result.position(of: day(6)) == 0.5)
        #expect(result.position(of: day(11)) == 1)
        #expect(result.position(of: day(12)) == nil)
    }

    @Test("dates are written in the athlete's time zone, and VoiceOver hears today's zone")
    func texts() {
        let result = graph(forms: [-5, -5, -5], today: 2)

        #expect(result.axisText(day(1), locale: locale) == "2 Jun")
        #expect(result.spokenSummary(locale: locale) == "From 2 June to 4 June. Today fitness 51, in the "
            + "Recovery zone. On 4 June fitness 52, in the Recovery zone.")
    }

    @Test("VoiceOver doesn't hear today twice, and hears the last day of a window without today")
    func summaryEnds() {
        let endsToday = graph(forms: [-5, -5, -5], today: 3, window: 3)
        let past = graph(forms: [-5, -40, -40], today: 20)

        #expect(endsToday.spokenSummary(locale: locale)
            == "From 2 June to 4 June. Today fitness 52, in the Recovery zone.")
        #expect(past.spokenSummary(locale: locale)
            == "From 2 June to 4 June. On 4 June fitness 52, in the Risk zone.")
    }

    @Test("a graph without figures says so")
    func emptySummary() {
        let result = graph(forms: [nil, nil], today: 20)

        #expect(result.coversWindow == false)
        #expect(result.spokenSummary(locale: locale) == "From 2 June to 3 June.")
    }

    @Test("a covered window without figures says there are none")
    func coveredEmptySummary() {
        // Metrics for every day, with nothing trained yet.
        let metrics = (0...3).map {
            FitnessMetrics(
                day: day($0), load: 0, ctl: 0, atl: 0, tsb: 0, monotony: .nan, strain: .nan,
                isProjected: false, isWarmingUp: false
            )
        }
        let result = FormGraph.make(
            metrics: metrics, window: day(1)...day(3), asOf: day(2), calendar: calendar, smoothingDaysBefore: 0
        )

        #expect(result.coversWindow)
        #expect(result.spokenSummary(locale: locale) == "From 2 June to 4 June. No figures.")
    }

    @Test("Risk fades out downwards from its highest limit, Detraining upwards from its lowest")
    func bandFades() throws {
        // Fatigue 40 to 80: Risk reaches up to 50 at most, Detraining down to 65 at least.
        let result = graph(forms: [10, -29], today: 10)
        let domain = 0.0...100.0
        #expect(result.smoothed.map(\.fatigue) == [40, 80])

        let risk = try #require(result.bandFade(of: .injuryRisk, in: domain))
        let detraining = try #require(result.bandFade(of: .detraining, in: domain))

        #expect(risk == FormGraphBandFade(solid: 0.5, clear: 1))
        #expect(detraining == FormGraphBandFade(solid: 0.35, clear: 0))
        #expect(result.bandFade(of: .training, in: domain) == nil)
    }

    @Test("a band beyond the vertical range, or a graph without figures, has no fade")
    func noBandFade() {
        #expect(graph(forms: [10, 10], today: 10).bandFade(of: .detraining, in: 0...50) == nil)
        #expect(graph(forms: [nil, nil], today: 10).bandFade(of: .injuryRisk, in: 0...50) == nil)
    }

    @Test("a date line stands before each week's first day, within the window")
    func dateLines() {
        // 1 June 2026 is a Monday; the window runs from Tuesday 2 June to Monday 22 June.
        let result = graph(forms: Array(repeating: -5, count: 21), today: 4)

        #expect(result.weekStarts == [day(7), day(14), day(21)])
        #expect(result.dateLines.map(\.day) == [day(7), day(14), day(21)])
        #expect(result.dateLines.first?.date == day(7).addingTimeInterval(-12 * 3600))
    }

    @Test("a week beginning on the window's first day has no line on its edge")
    func dateLineOnTheEdge() {
        let metrics = (6...14).map {
            FitnessMetrics(
                day: day($0), load: 0, ctl: 50, atl: 55, tsb: 0, monotony: .nan, strain: .nan,
                isProjected: false, isWarmingUp: false
            )
        }
        let result = FormGraph.make(metrics: metrics, window: day(7)...day(15), asOf: day(8), calendar: calendar)

        #expect(result.weekStarts == [day(7), day(14)])
        #expect(result.dateLines.map(\.day) == [day(14)])
    }

    @Test("a date gives way when today is close to it, and all of them to large text")
    func dateLabels() {
        let forms: [Double?] = Array(repeating: -5, count: 29)
        func labeled(today: Int, isLargeText: Bool = false) -> [Date] {
            graph(forms: forms, today: today).labeledDateLines(isLargeText: isLargeText).map(\.day)
        }

        #expect(labeled(today: 18) == [day(7), day(14), day(28)])
        #expect(labeled(today: 14) == [day(7), day(21), day(28)])
        #expect(labeled(today: 14, isLargeText: true).isEmpty)
        #expect(labeled(today: 100) == [day(7), day(14), day(21), day(28)])
        #expect(labeled(today: 100, isLargeText: true) == [day(7), day(21)])
    }

    @Test("a date near the window's end gives way to a Today that is kept inside the graph there")
    func labelsBesideTodayAtTheEnd() {
        // Today is at the window's start, so "Today" is moved in from 0 to 0.06. The next date line is 0.22 along from
        // a Monday and keeps its date; from a Tuesday it is 0.18 along, too close only to the moved "Today".
        let result = FormGraph.make(metrics: [], window: day(0)...day(30), asOf: day(0), calendar: calendar)
        let shifted = FormGraph.make(metrics: [], window: day(1)...day(31), asOf: day(1), calendar: calendar)

        #expect(result.labeledDateLines(isLargeText: false).map(\.day) == [day(7), day(14), day(21), day(28)])
        #expect(shifted.labeledDateLines(isLargeText: false).map(\.day) == [day(14), day(21), day(28)])
    }

    @Test("VoiceOver hears the zones of the circles nearest today")
    func spokenCircles() {
        let metrics = (0...12).map {
            FitnessMetrics(
                day: day($0), load: 0, ctl: 50, atl: 55, tsb: 0, monotony: .nan, strain: .nan,
                isProjected: false, isWarmingUp: false
            )
        }
        let result = FormGraph.make(
            metrics: metrics, window: day(1)...day(12), asOf: day(6), calendar: calendar,
            circleDays: Set([1, 2, 3, 4, 8].map { day($0) })
        )

        #expect(result.spokenSummary(locale: locale).hasSuffix(
            " Form on earlier training days: 3 June Recovery, 4 June Recovery, 5 June Recovery."
                + " Expected on planned days: 9 June Recovery."
        ))
    }

    @Test("on the default window every other week is dated, counted outwards from Today")
    func labelsOnTheDefaultWindow() {
        // 1 June is a Monday; the graph is made on the Saturday after it.
        let result = FormGraph.make(
            metrics: [], window: FormGraph.window(around: day(5), calendar: calendar), asOf: day(5), calendar: calendar
        )

        #expect(result.dateLines.count == 8)
        #expect(result.labeledDateLines(isLargeText: false).map(\.day) == [day(-21), day(-7), day(14)])
    }

    @Test("a window away from today, in another year, writes and says its years")
    func years() {
        let window = day(360)...day(390)
        let away = FormGraph.make(metrics: [], window: window, asOf: day(0), calendar: calendar)
        let current = FormGraph.make(metrics: [], window: window, asOf: day(370), calendar: calendar)

        #expect(away.showsYears)
        #expect(away.axisText(day(364), locale: locale) == "31 May 2027")
        #expect(away.spokenSummary(locale: locale) == "From 27 May 2027 to 26 June 2027.")
        #expect(!current.showsYears)
        #expect(current.axisText(day(364), locale: locale) == "31 May")
    }
}
