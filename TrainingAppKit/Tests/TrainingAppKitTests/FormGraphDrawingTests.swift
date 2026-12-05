import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("FormGraph drawing (IOS-103)")
struct FormGraphDrawingTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }()

    private let locale = Locale(identifier: "en_GB")

    /// The start of the day `offset` days from 1 June 2026.
    private func day(_ offset: Int) -> Date {
        let first = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1))!
        return calendar.date(byAdding: .day, value: offset, to: first)!
    }

    /// A graph from day 1 whose days have these forms, at fitness 50 and up by one a day. `nil` leaves a day out.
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
            metrics: metrics, window: day(1)...day(window ?? forms.count), asOf: day(today), calendar: calendar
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

    @Test("the line is cut at today, and what follows it is future")
    func futureParts() {
        let parts = graph(forms: [-5, -5, -5, -5], today: 2).lineParts

        #expect(parts.map(\.isFuture) == [false, true])
        #expect(parts.first?.points.last?.date == day(2))
        #expect(parts.last?.points.first?.date == day(2))
    }

    @Test("a missing day breaks the line, and a day alone is a dot")
    func gaps() {
        let result = graph(forms: [-5, -5, nil, -5, nil, -5, -5], today: 20)

        #expect(FormGraph.runs(of: result.days).map(\.count) == [2, 1, 2])
        #expect(result.lineParts.map { $0.points.count } == [2, 2])
        #expect(result.loneDays.map(\.day) == [day(4)])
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

        for part in result.lineParts {
            let middle = part.points[0].date.addingTimeInterval(
                part.points[1].date.timeIntervalSince(part.points[0].date) / 2
            )
            let fitness = (part.points[0].fitness + part.points[1].fitness) / 2
            let index = try #require(result.days.lastIndex { $0.day <= middle })
            let from = result.days[index], to = result.days[index + 1]
            let share = middle.timeIntervalSince(from.day) / to.day.timeIntervalSince(from.day)
            let start = result.band(for: part.zone, on: from, in: domain)
            let end = result.band(for: part.zone, on: to, in: domain)
            #expect(fitness >= start.lowerBound + (end.lowerBound - start.lowerBound) * share - 0.001)
            #expect(fitness <= start.upperBound + (end.upperBound - start.upperBound) * share + 0.001)
        }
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
        #expect(result.spokenSummary(locale: locale)
            == "From 2 June to 4 June. Today fitness 51, in the Recovery zone.")
    }

    @Test("a graph without figures says so")
    func emptySummary() {
        let result = graph(forms: [nil, nil], today: 20)

        #expect(result.spokenSummary(locale: locale) == "From 2 June to 3 June. No figures.")
    }
}
