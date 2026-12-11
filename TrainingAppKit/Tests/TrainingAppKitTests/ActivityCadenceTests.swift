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
}
