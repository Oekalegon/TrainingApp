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
        let gb = Locale(identifier: "en_GB")
        #expect(ActivityDistanceTrack.axisText(meters: 0, in: .metric, locale: gb) == "0 km")
        #expect(ActivityDistanceTrack.axisText(meters: 0, in: .imperial, locale: gb) == "0 mi")
        #expect(ActivityDistanceTrack.axisText(meters: 400, in: .metric, locale: gb) == "400 m")
        #expect(ActivityDistanceTrack.axisText(meters: 5000, in: .metric, locale: gb) == "5 km")
        #expect(ActivityDistanceTrack.axisText(meters: 2500, in: .metric, locale: gb) == "2.5 km")
        #expect(ActivityDistanceTrack.axisText(meters: 1609.344 * 3, in: .imperial, locale: gb) == "3 mi")
        #expect(ActivityDistanceTrack.axisText(meters: 804.672, in: .imperial, locale: gb) == "0.5 mi")
    }

    @Test("the time a distance was reached is found, and not one beyond the track")
    func inverse() throws {
        let track = track(Array(repeating: 4, count: 21))
        #expect(abs(try #require(track.elapsed(atMeters: 200)) - 50) < 1e-9)
        #expect(track.elapsed(atMeters: 401) == nil)
    }

    @Test("ticks are round distances, few, and at the time each was reached")
    func ticks() {
        // 4 m/s for 1000 s is 4 km: steps of 800 m give five ticks.
        let long = track(Array(repeating: 4, count: 201))
        let ticks = long.ticks(in: .metric)
        #expect(ticks.map(\.meters) == [800, 1600, 2400, 3200, 4000])
        #expect(abs(ticks[0].elapsed - 200) < 1e-9)
        // 400 m: 100 m steps give four.
        #expect(track(Array(repeating: 4, count: 21)).ticks(in: .metric).map(\.meters) == [100, 200, 300, 400])
        #expect(track([4]).ticks(in: .metric).isEmpty)
    }

    @Test("a run is never left with a single distance when a smaller step gives more")
    func notOneTick() {
        // 9.9 km: steps of 5 km would give one tick; 2 km gives four.
        let run = track(Array(repeating: 9.9, count: 201))
        #expect(run.totalMeters > 9_800 && run.totalMeters < 10_000)
        #expect(run.ticks(in: .metric).count >= 2)
        // 21 km, ticks every 5 km (the step's own count is 4).
        let half = track(Array(repeating: 21, count: 201))
        #expect(half.ticks(in: .metric).map(\.meters) == [5000, 10_000, 15_000, 20_000])
    }

    // MARK: The view model's kept results

    private func viewModel(speeds: [Double]) -> ActivityDetailViewModel {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let speed = speeds.enumerated().map { SpeedSample(time: start.addingTimeInterval(Double($0.offset) * 5), metersPerSecond: $0.element) }
        let activity = Activity(source: .manual, sport: .running, start: start, duration: Double(speeds.count) * 5, speed: speed)
        return ActivityDetailViewModel(activity: activity, athlete: AthleteProfile.fixture(timeZoneIdentifier: "UTC"))
    }

    @Test("the view model's ticks start at 0 and are kept; none without speed")
    func viewModelTicks() throws {
        let model = viewModel(speeds: Array(repeating: 4, count: 161))
        let ticks = model.distanceTicks(in: .metric)
        #expect(ticks.first?.meters == 0)
        #expect(ticks.first?.elapsed == 0)
        #expect(ticks.count > 1)
        #expect(model.distanceTicks(in: .metric).map(\.meters) == ticks.map(\.meters))
        #expect(viewModel(speeds: []).distanceTicks(in: .metric).isEmpty)
    }

    @Test("the view model's splits are those of its track, for each measure, and kept")
    func viewModelSplits() throws {
        let model = viewModel(speeds: Array(repeating: 4, count: 161))
        let km = try #require(ActivityPaceMeasure(sport: .running, system: .metric))
        let mile = try #require(ActivityPaceMeasure(sport: .running, system: .imperial))
        #expect(model.paceSplits(measure: km).count == 4)
        #expect(model.paceSplits(measure: km).map(\.seconds) == model.paceSplits(measure: km).map(\.seconds))
        #expect(model.paceSplits(measure: mile).count == 2)
    }

    @Test("the fastest split skips a short last one; none without splits")
    func fastest() throws {
        let measure = try #require(ActivityPaceMeasure(sport: .running, system: .metric))
        let splits = [
            ActivitySplit(id: 1, meters: 1000, seconds: 330, value: 330, isPartial: false),
            ActivitySplit(id: 2, meters: 1000, seconds: 320, value: 320, isPartial: false),
            ActivitySplit(id: 3, meters: 200, seconds: 50, value: 250, isPartial: true),
        ]
        #expect(measure.fastestSplit(in: splits)?.id == 2)
        #expect(measure.fastestSplit(in: []) == nil)
        let speed = try #require(ActivityPaceMeasure(sport: .cycling, system: .metric))
        let rides = [
            ActivitySplit(id: 1, meters: 1000, seconds: 120, value: 30, isPartial: false),
            ActivitySplit(id: 2, meters: 1000, seconds: 100, value: 36, isPartial: false),
        ]
        #expect(speed.fastestSplit(in: rides)?.id == 2)
        // The slowest is the opposite end, and also skips the short last split.
        #expect(measure.slowestSplit(in: splits)?.id == 1)
        #expect(measure.slowestSplit(in: []) == nil)
        #expect(speed.slowestSplit(in: rides)?.id == 1)
    }

    @Test("the view model's split rows come back, and are kept, rather than waiting on the cache's own lock")
    func splitRowsDoNotDeadlock() throws {
        let model = viewModel(speeds: Array(repeating: 4, count: 161))
        let measure = try #require(ActivityPaceMeasure(sport: .running, system: .metric))
        #expect(model.splitRows(measure: measure).count == 4)
        #expect(model.splitRows(measure: measure) == model.splitRows(measure: measure))
    }

    @Test("a split's row has the mean heart rate of the readings taken while it was run")
    func splitRowHeartRate() throws {
        // 1 km at 4 m/s (250 s), then 1 km at 2 m/s (500 s); heart rate 140 in the first, 160 in the second.
        let speeds = Array(repeating: 4.0, count: 51) + Array(repeating: 2.0, count: 100)
        let model = viewModel(speeds: speeds)
        let measure = try #require(ActivityPaceMeasure(sport: .running, system: .metric))
        let start = model.activity.start
        let readings = stride(from: 0.0, through: 740, by: 10).map {
            HeartRateSample(time: start.addingTimeInterval($0), bpm: $0 < 250 ? 140 : 160)
        }
        let rows = ActivitySplitRow.make(
            splits: model.paceSplits(measure: measure), track: model.distanceTrack, heartRate: readings, start: start)
        #expect(rows.map(\.averageBPM) == [140, 160])
        let none = ActivitySplitRow.make(
            splits: model.paceSplits(measure: measure), track: model.distanceTrack, heartRate: [], start: start)
        #expect(none.map(\.averageBPM) == [nil, nil])
    }

    @Test("a split's strength runs from 1 for the fastest to 0 for the slowest, in between by its figure")
    func relativeStrength() throws {
        let measure = try #require(ActivityPaceMeasure(sport: .running, system: .metric))
        let splits = [
            ActivitySplit(id: 1, meters: 1000, seconds: 300, value: 300, isPartial: false),
            ActivitySplit(id: 2, meters: 1000, seconds: 330, value: 330, isPartial: false),
            ActivitySplit(id: 3, meters: 1000, seconds: 360, value: 360, isPartial: false),
            ActivitySplit(id: 4, meters: 200, seconds: 40, value: 200, isPartial: true),
        ]
        #expect(measure.relativeStrength(of: 300, in: splits) == 1)
        #expect(measure.relativeStrength(of: 360, in: splits) == 0)
        #expect(measure.relativeStrength(of: 330, in: splits) == 0.5)
        // A short last split faster than the best is held to 1; all the same, or none, is 1.
        #expect(measure.relativeStrength(of: 200, in: splits) == 1)
        #expect(measure.relativeStrength(of: 300, in: [splits[0]]) == 1)
        #expect(measure.relativeStrength(of: 300, in: []) == 1)
        let speed = try #require(ActivityPaceMeasure(sport: .cycling, system: .metric))
        let rides = [
            ActivitySplit(id: 1, meters: 1000, seconds: 120, value: 30, isPartial: false),
            ActivitySplit(id: 2, meters: 1000, seconds: 100, value: 36, isPartial: false),
        ]
        #expect(speed.relativeStrength(of: 33, in: rides) == 0.5)
    }

    @Test("a split's bar spans the time it took, so a slow split is wider, and the bars follow one another")
    func splitBars() throws {
        // 4 m/s for 250 s (1 km), then 2 m/s for 500 s (1 km).
        let speeds = Array(repeating: 4.0, count: 51) + Array(repeating: 2.0, count: 100)
        let model = viewModel(speeds: speeds)
        let measure = try #require(ActivityPaceMeasure(sport: .running, system: .metric))
        let rows = ActivitySplitRow.make(
            splits: model.paceSplits(measure: measure), track: model.distanceTrack, heartRate: [], start: model.activity.start)
        let spans = try rows.map { try #require($0.span) }
        #expect(spans.count == 2)
        #expect(spans[0].lowerBound == 0)
        #expect(spans[0].upperBound == spans[1].lowerBound)
        #expect(spans[1].upperBound - spans[1].lowerBound > spans[0].upperBound - spans[0].lowerBound)
        let none = ActivitySplitRow.make(
            splits: model.paceSplits(measure: measure), track: ActivityDistanceTrack(speed: [], start: Date()),
            heartRate: [], start: model.activity.start)
        #expect(none.allSatisfy { $0.span == nil })
    }

    @Test("the spoken distance is the total, or nothing without speed")
    func spokenDistance() {
        #expect(viewModel(speeds: Array(repeating: 4, count: 161)).spokenDistance(in: .metric) == ", \(ActivityDistanceTrack.axisText(meters: 3200, in: .metric)) in total")
        #expect(viewModel(speeds: []).spokenDistance(in: .metric).isEmpty)
    }
}
