import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("ActivityPace")
struct ActivityPaceTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// Speed samples every 5 s from `speeds`, with `pauseAfter` skipping 300 s after that index.
    private func samples(_ speeds: [Double], pauseAfter: Int? = nil) -> [SpeedSample] {
        var time = 0.0
        return speeds.enumerated().map { index, speed in
            defer { time += index == pauseAfter ? 300 : 5 }
            return SpeedSample(time: start.addingTimeInterval(time), metersPerSecond: speed)
        }
    }

    private func measure(_ sport: Sport = .running, _ system: DistanceSystem = .metric) throws -> ActivityPaceMeasure {
        try #require(ActivityPaceMeasure(sport: sport, system: system))
    }

    // MARK: Measure

    @Test("sports without a pace have no measure")
    func noMeasure() {
        #expect(ActivityPaceMeasure(sport: .strength, system: .metric) == nil)
        #expect(ActivityPaceMeasure(sport: .other("Yoga"), system: .metric) == nil)
    }

    @Test("running is a pace per kilometre or mile, cycling a speed, swimming a pace per 100 m")
    func measures() throws {
        let run = try measure()
        #expect(run.value(secondsPerKilometer: 360) == 360)
        #expect(run.text(360) == "6:00 /km")
        let mile = try measure(.running, .imperial)
        #expect(abs(mile.value(secondsPerKilometer: 360) - 579.36) < 0.01)
        let ride = try measure(.cycling)
        #expect(abs(ride.value(secondsPerKilometer: 180) - 20) < 1e-9)
        #expect(ride.text(20) == "20.0 km/h")
        let miles = try measure(.cycling, .imperial)
        #expect(abs(miles.value(secondsPerKilometer: 180) - 12.427) < 0.001)
        let swim = try measure(.swimming)
        #expect(swim.value(secondsPerKilometer: 1200) == 120)
        #expect(swim.text(120) == "2:00 /100 m")
        #expect(try measure(.rowing).text(105) == "1:45 /500 m")
    }

    @Test("a pace is plotted negated so faster is higher; a speed is as it is")
    func plotting() throws {
        #expect(try measure().plotted(360) == -360)
        #expect(try measure(.cycling).plotted(20) == 20)
    }

    @Test("no distance gives no figure")
    func noDistance() throws {
        #expect(try measure().value(meters: 0, seconds: 10) == nil)
        #expect(try measure().value(meters: 1000, seconds: 300) == 300)
    }

    // MARK: Splits

    @Test("a steady 4 m/s run gives whole kilometres of 250 s")
    func steadySplits() throws {
        // 4 m/s for 800 s is 3200 m.
        let splits = ActivitySplit.make(speed: samples(Array(repeating: 4, count: 161)), measure: try measure())
        #expect(splits.count == 4)
        #expect(splits.map(\.id) == [1, 2, 3, 4])
        for split in splits.prefix(3) {
            #expect(abs(split.seconds - 250) < 0.5)
            #expect(abs(split.value - 250) < 0.5)
            #expect(!split.isPartial)
        }
        // The last 200 m, a pace over its own distance.
        let last = try #require(splits.last)
        #expect(last.isPartial)
        #expect(abs(last.meters - 200) < 1)
        #expect(abs(last.value - 250) < 1)
    }

    @Test("a faster second kilometre is a faster split")
    func fasterSecondSplit() throws {
        let speeds = Array(repeating: 3.0, count: 67) + Array(repeating: 5.0, count: 61)
        let splits = ActivitySplit.make(speed: samples(speeds), measure: try measure())
        #expect(splits.count >= 2)
        #expect(splits[1].value < splits[0].value)
    }

    @Test("a pause adds no time and no distance to a split")
    func pause() throws {
        let paused = ActivitySplit.make(speed: samples(Array(repeating: 4, count: 81), pauseAfter: 40), measure: try measure())
        let straight = ActivitySplit.make(speed: samples(Array(repeating: 4, count: 81)), measure: try measure())
        #expect(paused.count == straight.count)
        // The 300 s pause isn't in the second split's time: it's the moving time that is measured.
        #expect(abs(paused[0].seconds - straight[0].seconds) < 1)
    }

    @Test("a short last split is dropped, and too little distance gives none")
    func shortRuns() throws {
        // 1050 m: the last 50 m is under a tenth of a kilometre.
        #expect(ActivitySplit.make(speed: samples(Array(repeating: 4, count: 53)), measure: try measure()).count == 1)
        #expect(ActivitySplit.make(speed: samples(Array(repeating: 4, count: 5)), measure: try measure()).isEmpty)
        #expect(ActivitySplit.make(speed: [], measure: try measure()).isEmpty)
    }

    @Test("a mile split is 1609 m, and swimming splits every 100 m")
    func units() throws {
        let miles = ActivitySplit.make(speed: samples(Array(repeating: 4, count: 161)), measure: try measure(.running, .imperial))
        #expect(miles.count == 2)
        #expect(abs(miles[0].meters - 1609.344) < 0.01)
        let swim = ActivitySplit.make(speed: samples(Array(repeating: 1, count: 201)), measure: try measure(.swimming))
        #expect(swim.count == 10)
        #expect(abs(swim[0].value - 100) < 1)
    }

    @Test("readings that aren't numbers are ignored")
    func notNumbers() throws {
        var speeds = Array(repeating: 4.0, count: 161)
        speeds[20] = .nan
        speeds[30] = -2
        #expect(ActivitySplit.make(speed: samples(speeds), measure: try measure()).count == 4)
    }

    // MARK: Chart data and histogram

    private func chartData(_ speeds: [Double]) -> ActivityChartData {
        let activity = Activity(
            source: .manual, sport: .running, start: start, duration: Double(speeds.count) * 5, speed: samples(speeds))
        return ActivityChartData.make(for: activity, workout: nil)
    }

    @Test("a pace beyond the axis keeps its real value next to the drawn one")
    func unclamped() throws {
        // A long run at 4 m/s (4:10 /km) with a short walk at 1.2 m/s (13:53 /km).
        let data = chartData(Array(repeating: 4, count: 100) + Array(repeating: 1.2, count: 4))
        let slow = try #require(data.pace.last)
        let upper = try #require(data.paceDomain).upperBound
        #expect(slow.value == upper)
        #expect(try #require(slow.unclamped) > upper)
        #expect(abs(try #require(slow.unclamped) - 1000 / 1.2) < 20)
    }

    @Test("the histogram peaks at the pace most time was spent at, with zero bins either side")
    func histogramPeak() throws {
        let data = chartData(Array(repeating: 4, count: 80) + Array(repeating: 3, count: 20))
        let histogram = try #require(ActivityPaceHistogram.make(chartData: data, measure: try measure()))
        #expect(histogram.bins.first?.minutes == 0)
        #expect(histogram.bins.last?.minutes == 0)
        let peak = try #require(histogram.bins.max { $0.minutes < $1.minutes })
        // 4 m/s is 250 s/km, in the bin of 10 s from 250.
        #expect(peak.value == 250)
        #expect(histogram.domain.lowerBound == histogram.bins[0].value)
        let total = histogram.bins.reduce(0) { $0 + $1.minutes }
        #expect(total > 0)
    }

    @Test("no pace readings, no histogram")
    func noHistogram() throws {
        let data = chartData([])
        #expect(ActivityPaceHistogram.make(chartData: data, measure: try measure()) == nil)
    }

    @Test("a speed histogram is in km/h")
    func speedHistogram() throws {
        let data = chartData(Array(repeating: 6, count: 100))
        let histogram = try #require(ActivityPaceHistogram.make(chartData: data, measure: try measure(.cycling)))
        let peak = try #require(histogram.bins.max { $0.minutes < $1.minutes })
        // 6 m/s is 21.6 km/h, in the bin of 1 km/h from 21.
        #expect(peak.value == 21)
    }

    // MARK: Chart helpers

    @Test("the plotted domain runs low to high for a pace and for a speed")
    func plottedDomain() throws {
        let data = chartData(Array(repeating: 4, count: 60) + Array(repeating: 3, count: 60))
        let pace = try #require(data.plottedPaceDomain(in: try measure()))
        #expect(pace.lowerBound < pace.upperBound)
        #expect(pace.upperBound < 0)
        let speed = try #require(data.plottedPaceDomain(in: try measure(.cycling)))
        #expect(speed.lowerBound < speed.upperBound)
        #expect(speed.lowerBound > 0)
    }

    @Test("the nearest reading is found, and nothing without pace")
    func nearest() throws {
        let data = chartData(Array(repeating: 4, count: 60))
        let near = try #require(data.nearestPacePoint(to: 100))
        #expect(abs(near.elapsed - 100) <= 5)
        #expect(chartData([]).nearestPacePoint(to: 10) == nil)
    }

    @Test("a split's bar is longer for a faster split, and never empty")
    func bars() {
        #expect(ActivityPaceDetailScreen.barFraction(300, best: 300, style: .pace) == 1)
        #expect(ActivityPaceDetailScreen.barFraction(600, best: 300, style: .pace) == 0.5)
        #expect(ActivityPaceDetailScreen.barFraction(12, best: 24, style: .speed) == 0.5)
        #expect(ActivityPaceDetailScreen.barFraction(3000, best: 300, style: .pace) == 0.15)
    }

    @Test("the spoken summary gives the faster end first")
    func spoken() throws {
        let data = chartData(Array(repeating: 4, count: 60) + Array(repeating: 3, count: 60))
        let text = try measure().spokenSummary(of: data)
        #expect(text.hasPrefix("From 4:10 to 5:33 /km"))
        #expect(try measure().spokenSummary(of: chartData([])) == "No pace recorded")
    }
}
