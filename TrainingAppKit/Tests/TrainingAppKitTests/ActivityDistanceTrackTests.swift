import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("ActivityDistanceTrack")
struct ActivityDistanceTrackTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func track(_ speeds: [Double], pauseAfter: Int? = nil) -> ActivityDistanceTrack {
        var time = 0.0
        let samples = speeds.enumerated().map { index, speed -> SpeedSample in
            defer { time += index == pauseAfter ? 300 : 5 }
            return SpeedSample(time: start.addingTimeInterval(time), metersPerSecond: speed)
        }
        return ActivityDistanceTrack(speed: samples, start: start)
    }

    @Test("distance grows with speed over time and is interpolated between samples")
    func steady() throws {
        let track = track(Array(repeating: 4, count: 21))
        #expect(abs(track.totalMeters - 400) < 1e-9)
        #expect(abs(try #require(track.meters(atElapsed: 50)) - 200) < 1e-9)
        #expect(abs(try #require(track.meters(atElapsed: 52.5)) - 210) < 1e-9)
    }

    @Test("before the first and after the last sample the distance is held")
    func ends() throws {
        let track = track(Array(repeating: 4, count: 21))
        #expect(track.meters(atElapsed: -5) == 0)
        #expect(abs(try #require(track.meters(atElapsed: 5000)) - 400) < 1e-9)
    }

    @Test("a pause adds no distance")
    func pause() throws {
        let paused = track(Array(repeating: 4, count: 21), pauseAfter: 10)
        #expect(abs(paused.totalMeters - 380) < 1e-9)
    }

    @Test("no samples is an empty track with no distances")
    func empty() {
        let track = track([4])
        #expect(track.isEmpty)
        #expect(track.meters(atElapsed: 10) == nil)
    }

    @Test("distances are written in m, km or mi")
    func text() {
        #expect(ActivityDistanceTrack.axisText(meters: 400, in: .metric) == "400 m")
        #expect(ActivityDistanceTrack.axisText(meters: 5000, in: .metric) == "5 km")
        #expect(ActivityDistanceTrack.axisText(meters: 2500, in: .metric) == "2.5 km")
        #expect(ActivityDistanceTrack.axisText(meters: 1609.344 * 3, in: .imperial) == "3 mi")
        #expect(ActivityDistanceTrack.axisText(meters: 804.672, in: .imperial) == "0.5 mi")
    }

    @Test("the time a distance was reached is found, and not one beyond the track")
    func inverse() throws {
        let track = track(Array(repeating: 4, count: 21))
        #expect(abs(try #require(track.elapsed(atMeters: 200)) - 50) < 1e-9)
        #expect(track.elapsed(atMeters: 401) == nil)
    }

    @Test("ticks are round distances, few, and at the time each was reached")
    func ticks() {
        // 4 m/s for 1000 s is 4 km: steps of 1 km give four ticks.
        let long = track(Array(repeating: 4, count: 201))
        let ticks = long.ticks(in: .metric)
        #expect(ticks.map(\.meters) == [1000, 2000, 3000, 4000])
        #expect(abs(ticks[0].elapsed - 250) < 1e-9)
        // 400 m: 100 m steps give four.
        #expect(track(Array(repeating: 4, count: 21)).ticks(in: .metric).map(\.meters) == [100, 200, 300, 400])
        #expect(track([4]).ticks(in: .metric).isEmpty)
    }
}
