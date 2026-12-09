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

    @Test("distances are written in km or mi, with a decimal under 10")
    func text() {
        #expect(ActivityDistanceTrack.axisText(meters: 0, in: .metric) == "0 km")
        #expect(ActivityDistanceTrack.axisText(meters: 4240, in: .metric) == "4.2 km")
        #expect(ActivityDistanceTrack.axisText(meters: 12_400, in: .metric) == "12 km")
        #expect(ActivityDistanceTrack.axisText(meters: 1609.344 * 3, in: .imperial) == "3.0 mi")
    }
}
