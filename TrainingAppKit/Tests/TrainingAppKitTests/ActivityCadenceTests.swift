import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("ActivityCadence")
struct ActivityCadenceTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// A sample every 10 s from `values`, with a pause of `pause` seconds after index `pauseAfter`.
    private func samples(_ values: [Double], pauseAfter: Int? = nil, pause: Double = 300) -> [CadenceSample] {
        var time = 0.0
        return values.enumerated().map { index, value in
            defer { time += index == pauseAfter ? pause : 10 }
            return CadenceSample(time: start.addingTimeInterval(time), perMinute: value)
        }
    }

    private func make(
        _ samples: [CadenceSample]?, sport: Sport = .running, stats: CadenceStats? = nil
    ) -> ActivityCadence? {
        let activity = Activity(
            source: .manual, sport: sport, start: start, duration: 600, cadence: stats, cadenceSamples: samples)
        return ActivityCadence.make(activity: activity, duration: activity.duration)
    }

    @Test("left out without samples, with a single one, or for a ride")
    func missingData() {
        #expect(make(nil) == nil)
        #expect(make([]) == nil)
        #expect(make(samples([170])) == nil)
        #expect(make(samples([80, 85, 90]), sport: .cycling) == nil)
    }

    @Test("the figures are the activity's own when stored, else worked out from the samples")
    func figures() throws {
        let stored = CadenceStats(min: 150, max: 190, mean: 171, median: 170)
        let withStats = try #require(make(samples([160, 170, 180]), stats: stored))
        #expect(withStats.median == 170)
        #expect(withStats.maximum == 190)
        let worked = try #require(make(samples([160, 170, 180, 200])))
        #expect(worked.median == 175)
        #expect(worked.maximum == 200)
    }

    @Test("a pause starts a new segment")
    func segments() throws {
        let cadence = try #require(make(samples([170, 172, 168, 171], pauseAfter: 1)))
        #expect(Set(cadence.points.map(\.segment)) == [0, 1])
    }

    @Test("the axis has room and is at least 30 tall, in tens")
    func domain() throws {
        let steady = try #require(make(samples([170, 171, 170])))
        #expect(steady.yDomain == 150...190)
        let wide = try #require(make(samples([120, 190, 150])))
        #expect(wide.yDomain == 120...190)
    }

    @Test("spoken summary")
    func spoken() throws {
        let cadence = try #require(make(samples([150, 182, 170])))
        #expect(cadence.spokenSummary == "From 150 to 182 steps a minute, 170 median")
    }

    @Test("long activities are averaged down to at most the chart's points")
    func downsamples() throws {
        // Two hours of a reading every 10 s: 720 samples, over the 400 points a chart draws.
        let values = (0..<720).map { 160 + Double($0 % 20) }
        let activity = Activity(
            source: .manual, sport: .running, start: start, duration: 7200, cadenceSamples: samples(values))
        let cadence = try #require(ActivityCadence.make(activity: activity, duration: 7200))
        #expect(cadence.points.count <= ActivityChartData.maximumPoints)
        #expect(cadence.points.count > 100)
        #expect(Set(cadence.points.map(\.segment)) == [0])
    }

    @Test("readings before the start and zero readings are left out, and unsorted ones are put in order")
    func filtersAndSorts() throws {
        let early = CadenceSample(time: start.addingTimeInterval(-30), perMinute: 250)
        let zero = CadenceSample(time: start.addingTimeInterval(15), perMinute: 0)
        let shuffled = (samples([160, 170, 180]) + [early, zero]).reversed()
        let cadence = try #require(make(Array(shuffled)))
        #expect(cadence.maximum == 180)
        #expect(cadence.median == 170)
        #expect(cadence.points.map(\.elapsed) == cadence.points.map(\.elapsed).sorted())
    }

    @Test("a reading alone between two pauses is its own segment")
    func loneReading() throws {
        // Steady readings every 10 s, a pause, one reading, a pause, and steady readings again.
        let offsets = [0.0, 10, 20, 30, 40, 400, 800, 810, 820, 830, 840]
        let readings = offsets.map { CadenceSample(time: start.addingTimeInterval($0), perMinute: 170) }
        let cadence = try #require(make(readings))
        let counts = Dictionary(cadence.points.map { ($0.segment, 1) }, uniquingKeysWith: +)
        #expect(counts.values.contains(1))
        #expect(counts.count == 3)
    }

    @Test("the detail view model has the cadence for a run, and none for a ride or without samples")
    func viewModelWiring() {
        func model(_ sport: Sport, _ cadence: [CadenceSample]?) -> ActivityDetailViewModel {
            ActivityDetailViewModel(
                activity: Activity(source: .manual, sport: sport, start: start, duration: 600, cadenceSamples: cadence),
                athlete: AthleteProfile.fixture(timeZoneIdentifier: "UTC"))
        }
        #expect(model(.running, samples([160, 170, 180])).cadence != nil)
        #expect(model(.hiking, samples([100, 110, 120])).cadence != nil)
        #expect(model(.cycling, samples([80, 85, 90])).cadence == nil)
        #expect(model(.running, nil).cadence == nil)
    }
}
