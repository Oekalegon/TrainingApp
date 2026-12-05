import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("FormZoneLimits (IOS-102)")
struct FormZoneLimitsTests {
    @Test("the limits are exactly where TrainingKit's zones change", arguments: [
        PlanGuardrails(),
        PlanGuardrails(minTSBOnRaceDay: 0, maxTSBOnRaceDay: 17.3),
    ])
    func limitsMatchTrainingKit(guardrails: PlanGuardrails) throws {
        let limits = FormZoneLimits(guardrails: guardrails)

        for zone in TSBZone.allCases.dropFirst() {
            let limit = try #require(limits.lowerLimit(of: zone))
            #expect(TSBZone(tsb: limit, guardrails: guardrails) == zone)
            #expect(TSBZone(tsb: limit.nextDown, guardrails: guardrails) != zone)
        }
    }

    @Test("the race zone's limits are the guardrails' race-day ones")
    func raceLimitsFollowGuardrails() {
        let limits = FormZoneLimits(guardrails: PlanGuardrails(minTSBOnRaceDay: 2, maxTSBOnRaceDay: 18))

        #expect(limits.lowerLimit(of: .race) == 2)
        #expect(limits.upperLimit(of: .race) == 18)
        #expect(limits.upperLimit(of: .recovery) == 2)
        #expect(limits.lowerLimit(of: .detraining) == 18)
    }

    @Test("the Form charts' bands lie at the same limits, within their own range")
    func chartBands() {
        let limits = TSBZone.allCases.compactMap { FormZoneLimits.standard.lowerLimit(of: $0) }

        #expect(TSBZoneBand.all.map(\.zone) == TSBZone.allCases)
        #expect(TSBZoneBand.boundaries == limits)
        #expect(TSBZoneBand.all.map(\.lowerBound) == [TSBZoneBand.domain.lowerBound] + limits)
        #expect(TSBZoneBand.all.map(\.upperBound) == limits + [TSBZoneBand.domain.upperBound])
    }

    @Test("the outermost zones have no end")
    func outerZonesAreOpen() {
        let limits = FormZoneLimits()

        #expect(limits.lowerLimit(of: .injuryRisk) == nil)
        #expect(limits.upperLimit(of: .detraining) == nil)
    }
}

@Suite("FormGraph (IOS-102)")
struct FormGraphTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }()

    /// The start of the day `offset` days from 1 June 2026.
    private func day(_ offset: Int) -> Date {
        let first = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1))!
        return calendar.date(byAdding: .day, value: offset, to: first)!
    }

    private func metrics(_ offset: Int, ctl: Double, atl: Double) -> FitnessMetrics {
        FitnessMetrics(
            day: day(offset), load: 0, ctl: ctl, atl: atl, tsb: 0, monotony: .nan, strain: .nan,
            isProjected: false, isWarmingUp: false
        )
    }

    /// A graph without smoothing, unless days before are given.
    private func graph(
        _ metrics: [FitnessMetrics], window: ClosedRange<Int>, today: Int, before: Int = 0
    ) -> FormGraph {
        FormGraph.make(
            metrics: metrics, window: day(window.lowerBound)...day(window.upperBound), asOf: day(today),
            calendar: calendar, smoothingDaysBefore: before
        )
    }

    @Test("a day shows the previous day's fitness and fatigue")
    func previousDayValues() throws {
        let result = graph(
            [metrics(0, ctl: 40, atl: 45), metrics(1, ctl: 42, atl: 60), metrics(2, ctl: 41, atl: 50)],
            window: 1...2, today: 2
        )

        #expect(result.days.map(\.day) == [day(1), day(2)])
        #expect(result.days.map(\.fitness) == [40, 42])
        #expect(result.days.map(\.fatigue) == [45, 60])
        #expect(result.days.map(\.form) == [-5, -18])
        #expect(result.days.map(\.zone) == [.recovery, .training])
    }

    @Test("form and zone agree with TrainingKit's for every day")
    func agreesWithTrainingKit() throws {
        let loads = (0..<120).map { offset in
            DayLoad(day: day(offset), load: offset % 9 == 8 ? 0 : Double(20 + offset * 37 % 160), isProjected: offset > 90)
        }
        let series = FitnessMetricsCalculator().metrics(for: loads, parameters: LoadModelParameters(), seed: nil)

        let result = graph(series.shuffled(), window: 1...119, today: 90)

        #expect(result.days.count == 119)
        for (point, own) in zip(result.days, series.dropFirst()) {
            #expect(point.day == own.day)
            #expect(point.form == own.tsb)
            #expect(point.zone == own.tsbZone())
        }
    }

    @Test("a form on a zone limit belongs to the zone above it", arguments: [
        (-30.5, TSBZone.injuryRisk), (-30.0, .training), (-10.5, .training), (-10.0, .recovery),
        (4.5, .recovery), (5.0, .race), (24.5, .race), (25.0, .detraining),
    ])
    func zoneLimits(form: Double, zone: TSBZone) throws {
        let result = graph([metrics(0, ctl: 50, atl: 50 - form)], window: 1...1, today: 1)

        #expect(try #require(result.days.first).zone == zone)
    }

    @Test("past runs up to today and future from today on, so they meet")
    func pastAndFuture() {
        let series = (0...5).map { metrics($0, ctl: 30 + Double($0), atl: 30) }

        let result = graph(series, window: 1...5, today: 3)

        #expect(result.past.map(\.day) == [day(1), day(2), day(3)])
        #expect(result.future.map(\.day) == [day(3), day(4), day(5)])
        #expect(result.todayFigures?.fitness == 32)
    }

    @Test("today is the day the moment falls in")
    func todayIsADay() {
        let result = FormGraph.make(
            metrics: [metrics(0, ctl: 30, atl: 30)], window: day(1)...day(1),
            asOf: day(1).addingTimeInterval(23 * 3600), calendar: calendar
        )

        #expect(result.today == day(1))
        #expect(result.todayFigures != nil)
    }

    @Test("a window all past or all to come has no figures on the other side, nor today's")
    func windowBesideToday() {
        let series = (0...3).map { metrics($0, ctl: 30, atl: 30) }

        let past = graph(series, window: 1...3, today: 10)
        let future = graph(series, window: 1...3, today: -10)

        #expect(past.past.count == 3)
        #expect(past.future.isEmpty)
        #expect(past.todayFigures == nil)
        #expect(future.past.isEmpty)
        #expect(future.future.count == 3)
    }

    @Test("a day without the day before it in the metrics has no figures")
    func missingPreviousDay() {
        let series = [metrics(1, ctl: 30, atl: 20), metrics(2, ctl: 31, atl: 21), metrics(4, ctl: 32, atl: 22)]

        let result = graph(series, window: 0...6, today: 3)

        #expect(result.days.map(\.day) == [day(2), day(3), day(5)])
        #expect(result.window == day(0)...day(6))
    }

    @Test("days before anything was trained or planned have no figures")
    func nothingTrainedYet() {
        let series = [
            metrics(0, ctl: 0, atl: 0), metrics(1, ctl: 0, atl: 0), metrics(2, ctl: 2, atl: 12),
            metrics(3, ctl: 1.9, atl: 10),
        ]

        let result = graph(series, window: 1...4, today: 4)

        #expect(result.days.map(\.day) == [day(3), day(4)])
    }

    @Test("no metrics make an empty graph with a vertical range all the same")
    func noHistory() {
        let result = graph([], window: 0...6, today: 3)

        #expect(result.days.isEmpty)
        #expect(result.todayFigures == nil)
        #expect(result.fitnessDomain == 0...10)
        #expect(!result.coversWindow)
    }

    @Test("a window across the clock change keeps one entry per day")
    func clockChange() {
        // 25 October 2026, when Amsterdam's clocks go back, is 146 days after 1 June.
        let series = (143...149).map { metrics($0, ctl: Double($0), atl: 100) }

        let result = graph(series, window: 144...149, today: 146)

        #expect(result.days.map(\.day) == (144...149).map(day))
        #expect(result.days.map(\.fitness) == (143...148).map(Double.init))
    }

    @Test("the vertical range starts at zero and fits the fitness line, not fatigue")
    func fitnessDomain() {
        let flat = graph([metrics(0, ctl: 50, atl: 150)], window: 1...1, today: 1)
        let wide = graph([metrics(0, ctl: 20, atl: 5), metrics(1, ctl: 120, atl: 5)], window: 1...2, today: 1)
        let low = graph([metrics(0, ctl: 2, atl: 12)], window: 1...1, today: 1)

        #expect(flat.fitnessDomain == 0...60)
        #expect(wide.fitnessDomain == 0...138)
        #expect(low.fitnessDomain == 0...12)
    }

    @Test("the vertical range holds a circle above the averaged line")
    func domainHoldsTheCircles() {
        let series = [metrics(0, ctl: 40, atl: 40), metrics(1, ctl: 40, atl: 40), metrics(2, ctl: 100, atl: 40)]

        let result = graph(series, window: 1...3, today: 3, before: 6)

        // Days weighed 9/16, 3/4 and 1: the line ends well below the last day's circle.
        #expect(abs(result.smoothed[2].fitness - 152.5 / 2.3125) < 1e-9)
        #expect(result.fitnessDomain == 0...115)
    }

    @Test("the drawn days average the days up to each day, older days weighing less, and the days stay as they are")
    func smoothing() {
        let series = (-3...12).map { metrics($0, ctl: 50, atl: $0 == 6 ? 120 : 50) }

        let result = graph(series, window: 4...10, today: 7, before: 6)

        // Day 7 shows the hard day 6. Of the seven days weighed it is the newest that day, and a step older each day
        // after, weighing three quarters of what it did the day before.
        #expect(result.days.map(\.fatigue) == [50, 50, 50, 120, 50, 50, 50])
        #expect(result.smoothed.map(\.day) == result.days.map(\.day))
        let total = (0...6).reduce(0.0) { $0 + pow(0.75, Double($1)) }
        let expected = [0, 0, 0] + (0...3).map { 70 * pow(0.75, Double($0)) / total }
        for (drawn, more) in zip(result.smoothed, expected) {
            #expect(abs(drawn.fatigue - (50 + more)) < 1e-9)
            #expect(abs(drawn.fitness - 50) < 1e-9)
        }
        #expect(result.todayFigures?.zone == .injuryRisk)
        #expect(result.smoothed[3].zone == .training)
    }

    @Test("what comes after a day doesn't move its place on the line")
    func laterDaysDontCount() {
        let planned = (-3...12).map { metrics($0, ctl: 50, atl: $0 >= 7 ? 150 : 50) }
        let rest = (-3...12).map { metrics($0, ctl: 50, atl: 50) }

        let hard = graph(planned, window: 4...10, today: 7, before: 6)
        let easy = graph(rest, window: 4...10, today: 7, before: 6)

        #expect(hard.past == easy.past)
        #expect(hard.future != easy.future)
    }

    @Test("a circle shows its day's own fitness and zone, however far the line averages")
    func circlesAreTheDays() {
        let series = (0...12).map { metrics($0, ctl: 50 + Double($0), atl: $0 == 6 ? 120 : 50) }

        let averaged = graph(series, window: 4...10, today: 7, before: 6)
        let plain = graph(series, window: 4...10, today: 7, before: 0)

        #expect(averaged.markers == plain.markers)
        #expect(averaged.markers.map(\.value) == averaged.days.map(\.fitness))
        #expect(averaged.markers.map(\.zone) == averaged.days.map(\.zone))
    }

    @Test("only today and the days asked for get a circle")
    func circleDays() {
        let series = (0...5).map { metrics($0, ctl: 30, atl: 30) }

        let result = FormGraph.make(
            metrics: series, window: day(1)...day(5), asOf: day(3), calendar: calendar, smoothingDaysBefore: 0,
            circleDays: [day(2), day(5)]
        )

        #expect(result.markers.map(\.day) == [day(2), day(3), day(5)])
        #expect(result.days.count == 5)
    }

    @Test("at the start of a history the average takes the days there are")
    func smoothingAtAStart() {
        let series = [metrics(0, ctl: 0, atl: 0), metrics(1, ctl: 10, atl: 40), metrics(2, ctl: 24, atl: 68)]

        let result = graph(series, window: 1...3, today: 3, before: 6)

        #expect(result.days.map(\.day) == [day(2), day(3)])
        #expect(result.smoothed.map(\.fitness) == [10, 18])
        #expect(result.smoothed.map(\.fatigue) == [40, 56])
    }

    @Test("with smoothing, a window is covered only with the days the average reaches before it")
    func smoothedCoverage() {
        let series = (-3...9).map { metrics($0, ctl: 30, atl: 30) }

        #expect(graph(series, window: 4...10, today: 5, before: 6).coversWindow)
        #expect(!graph(Array(series.dropFirst()), window: 4...10, today: 5, before: 6).coversWindow)
        #expect(!graph(Array(series.dropLast()), window: 4...10, today: 5, before: 6).coversWindow)
    }

    @Test("a window is covered when the metrics hold every day it needs, also days without figures")
    func coverage() {
        let series = (0...3).map { metrics($0, ctl: 0, atl: 0) }

        #expect(graph(series, window: 1...4, today: 2).coversWindow)
        #expect(!graph(series, window: 0...4, today: 2).coversWindow)
        #expect(!graph(series, window: 1...5, today: 2).coversWindow)
        #expect(!graph(series.filter { $0.day != day(2) }, window: 1...4, today: 2).coversWindow)
    }

    @Test("a zone's band lies at fatigue plus its limits, and the fitness line is in the band of its zone")
    func bandsFollowFatigue() throws {
        let result = graph([metrics(0, ctl: 50, atl: 60)], window: 1...1, today: 1)
        let point = try #require(result.days.first)
        let domain = 0.0...100.0

        #expect(result.band(for: .injuryRisk, on: point, in: domain) == 0...30)
        #expect(result.band(for: .training, on: point, in: domain) == 30...50)
        #expect(result.band(for: .recovery, on: point, in: domain) == 50...65)
        #expect(result.band(for: .race, on: point, in: domain) == 65...85)
        #expect(result.band(for: .detraining, on: point, in: domain) == 85...100)
        #expect(result.band(for: point.zone, on: point, in: domain).contains(point.fitness))
    }

    @Test("limits beyond the vertical range keep their place, and the outermost zones beyond it have no height")
    func bandsBeyondTheRange() throws {
        let result = graph([metrics(0, ctl: 50, atl: 60)], window: 1...1, today: 1)
        let point = try #require(result.days.first)
        let domain = 45.0...55.0

        #expect(result.band(for: .injuryRisk, on: point, in: domain) == 30...30)
        #expect(result.band(for: .training, on: point, in: domain) == 30...50)
        #expect(result.band(for: .recovery, on: point, in: domain) == 50...65)
        #expect(result.band(for: .detraining, on: point, in: domain) == 85...85)
    }

    @Test("the default window reaches five weeks back and three ahead")
    func defaultWindow() {
        let window = FormGraph.window(around: day(40).addingTimeInterval(15 * 3600), calendar: calendar)

        #expect(window == day(5)...day(61))
        #expect(FormGraph.metricsRange(for: window, calendar: calendar) == day(-9)...day(61))
    }

    @Test("the average across a missing day takes the days that have figures")
    func smoothingAcrossAGap() throws {
        // Day 2 shows day 1, which is missing: day 3 averages its own figures and those of day 1, two days back.
        let result = graph([metrics(0, ctl: 40, atl: 40), metrics(2, ctl: 80, atl: 80)], window: 1...3, today: 3, before: 2)

        #expect(result.days.map(\.day) == [day(1), day(3)])
        let last = try #require(result.smoothed.last)
        let weight = FormGraph.smoothingFade * FormGraph.smoothingFade
        #expect(abs(last.fitness - (80 + weight * 40) / (1 + weight)) < 1e-9)
    }

    @Test("the vertical range reaches a higher peak than the window's, and the window's above a lower one")
    func domainWithAPeak() {
        let own = [metrics(0, ctl: 40, atl: 40), metrics(1, ctl: 40, atl: 40)]
        func graph(peak: Double?) -> FormGraph {
            FormGraph.make(
                metrics: own, window: day(1)...day(2), asOf: day(2), calendar: calendar, smoothingDaysBefore: 0,
                fitnessPeak: peak
            )
        }

        #expect(graph(peak: nil).fitnessDomain == 0...50)
        #expect(graph(peak: 100).fitnessDomain == 0...115)
        #expect(graph(peak: 20).fitnessDomain == 0...50)
    }
}
