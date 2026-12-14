import Foundation
import GeoCore
import Testing
import Tracks
import TrainingCore
@testable import TrainingAppKit

@Suite("ActivityElevation")
struct ActivityElevationTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    /// A sample every 5 s from `offsets`' altitudes, with a pause of `pause` seconds after index `pauseAfter`.
    private func samples(_ meters: [Double], pauseAfter: Int? = nil, pause: Double = 300) -> [ElevationSample] {
        var time = 0.0
        return meters.enumerated().map { index, value in
            defer { time += index == pauseAfter ? pause : 5 }
            return ElevationSample(time: start.addingTimeInterval(time), meters: value)
        }
    }

    private func activity(
        _ samples: [ElevationSample]?, elevation: ElevationStats? = nil, recorded: RecordedElevation? = nil,
        speed: [SpeedSample] = []
    ) -> Activity {
        Activity(
            source: .manual, sport: .running, start: start, duration: 600, speed: speed, elevation: elevation,
            elevationSamples: samples, recordedElevation: recorded)
    }

    private func make(_ activity: Activity) -> ActivityElevation? {
        ActivityElevation.make(
            activity: activity, duration: activity.duration,
            track: ActivityDistanceTrack(speed: activity.speed, start: start))
    }

    @Test("a reading's grade is found within half a minute, or a bucket of the line on a long activity (IOS-152)")
    func gradeLookupReach() throws {
        // Eight hours, a reading every 75 s: one per bucket of the 400-point line, so between two readings is 37.5 s.
        let long = (0..<400).map { ElevationSample(time: start.addingTimeInterval(Double($0) * 75), meters: 100 + Double($0)) }
        let speeds = (0..<500).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 60), metersPerSecond: 3) }
        let run = Activity(source: .manual, sport: .running, start: start, duration: 30_000, speed: speeds, elevationSamples: long)
        let elevation = try #require(ActivityElevation.make(
            activity: run, duration: 30_000, track: ActivityDistanceTrack(speed: speeds, start: start)))
        #expect(elevation.grade(atElapsed: 37.5 + 75 * 100) != nil)
        // A short one keeps its half minute.
        let short = try #require(make(activity(samples([1, 2, 3, 4, 5, 6]), speed: (0..<40).map {
            SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: 3)
        })))
        #expect(short.grade(atElapsed: 25 + 28) != nil)
        #expect(short.grade(atElapsed: 25 + 40) == nil)
    }

    @Test("across a pause only a reading within ten seconds counts, since the nearest may be of another stretch (IOS-152)")
    func gradeLookupAcrossPause() throws {
        let readings = samples([1, 2, 3, 4, 5, 6, 7, 8], pauseAfter: 3, pause: 900)
        let speeds = (0..<400).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: 3) }
        let elevation = try #require(make(activity(readings, speed: speeds)))
        // The readings are at 0, 5, 10, 15, then 915, 920, 925, 930.
        #expect(elevation.grade(atElapsed: 18) != nil)
        #expect(elevation.grade(atElapsed: 30) == nil)
        #expect(elevation.grade(atElapsed: 910) != nil)
        #expect(elevation.grade(atElapsed: 890) == nil)
    }

    @Test("left out when not worked out yet, empty, or a single reading")
    func missingData() {
        #expect(make(activity(nil)) == nil)
        #expect(make(activity([])) == nil)
        #expect(make(activity(samples([12]))) == nil)
    }

    @Test("the figures are the activity's own, with the median and the Watch's totals")
    func figures() throws {
        let stats = ElevationStats(gainMeters: 40, lossMeters: 35, minMeters: 2, maxMeters: 30)
        let recorded = RecordedElevation(gainMeters: 52, lossMeters: nil)
        let elevation = try #require(make(activity(samples([2, 4, 30, 8]), elevation: stats, recorded: recorded)))
        #expect(elevation.stats == stats)
        #expect(elevation.medianMeters == 6)
        #expect(elevation.recorded == recorded)
    }

    @Test("without stored stats they are worked out from the samples; empty Watch totals count as none")
    func fallbacks() throws {
        let elevation = try #require(make(activity(
            samples([10, 20, 15]), recorded: RecordedElevation(gainMeters: nil, lossMeters: nil))))
        #expect(elevation.stats.gainMeters == 10)
        #expect(elevation.stats.lossMeters == 5)
        #expect(elevation.medianMeters == 15)
        #expect(elevation.recorded == nil)
    }

    @Test("a pause breaks the line, and has no reading")
    func pause() throws {
        let elevation = try #require(make(activity(samples([10, 11, 12, 13], pauseAfter: 1))))
        #expect(elevation.points.map(\.segment) == [0, 0, 1, 1])
        #expect(elevation.point(at: 150) == nil)
        #expect(elevation.point(at: 3)?.meters == 11)
        #expect(elevation.point(at: 500) == nil)
    }

    @Test("a flat run keeps an axis of at least the minimum span, in feet too")
    func flatDomain() throws {
        let elevation = try #require(make(activity(samples([5, 5, 5]))))
        let metric = elevation.yDomain(in: .metric)
        #expect(metric.contains(5) && metric.upperBound - metric.lowerBound >= ActivityElevation.minimumSpan)
        #expect(elevation.yDomain(in: .imperial).contains(5 / 0.3048))
    }

    /// 2 m/s: 10 m each 5 s sample.
    private func steady(_ count: Int) -> [SpeedSample] {
        (0..<count).map { SpeedSample(time: start.addingTimeInterval(Double($0) * 5), metersPerSecond: 2) }
    }

    /// A profile with a reading every 10 m: `legs` are lengths in metres and the height gained over each.
    private func climbs(_ legs: [(Double, Double)], down: Bool = false) -> [ActivityClimb] {
        var distances = [0.0], altitudes = [10.0]
        for (length, rise) in legs {
            let (from, base) = (distances[distances.count - 1], altitudes[altitudes.count - 1])
            for step in 1...Int(length / 10) {
                distances.append(from + Double(step) * 10)
                altitudes.append(base + rise * Double(step) * 10 / length)
            }
        }
        // 2 m/s.
        let profile = ActivityClimb.Profile(
            distances: distances, altitudes: altitudes, times: distances.map { $0 / 2 },
            elapsed: distances.map { $0 / 2 })
        return down ? ActivityClimb.descents(in: profile) : ActivityClimb.climbs(in: profile)
    }

    @Test("a climb is found without the flat around it")
    func climb() throws {
        let found = climbs([(500, 0), (400, 20), (500, 0), (300, -20)])
        #expect(found.count == 1)
        let climb = try #require(found.first)
        #expect(climb.startMeters == 500)
        #expect(climb.lengthMeters == 400)
        #expect(abs(climb.heightMeters - 20) < 0.001)
        #expect(abs(climb.grade - 0.05) < 0.001)
        #expect(climb.seconds == 200)
        #expect(climb.span == 250...450)
        #expect(climb.heights.count == ActivityClimb.shapeSteps + 1)
        #expect(climb.heights.first == 0 && abs((climb.heights.last ?? 0) - 20) < 0.001)
        #expect(climb.grades.count == ActivityClimb.shapeSteps)
        #expect(climb.grades.allSatisfy { abs($0 - 0.05) < 0.001 })
    }

    @Test("a small dip is part of a climb; a larger one or a long flat step makes two")
    func dips() {
        #expect(climbs([(300, 15), (50, -3), (300, 15)]).count == 1)
        #expect(climbs([(300, 15), (100, -8), (300, 15)]).count == 2)
        #expect(climbs([(300, 15), (1500, 0), (300, 15)]).count == 2)
    }

    @Test("a long gentle lead-in or tail doesn't take the climb with it")
    func gentleTail() throws {
        let climb = try #require(climbs([(300, 24), (2000, 44)]).first)
        #expect(climb.lengthMeters == 300)
        #expect(abs(climb.grade - 0.08) < 0.001)
        #expect(climbs([(2000, 44), (300, 24)]).first?.lengthMeters == 300)
        let descent = try #require(climbs([(400, -32), (1000, -30)], down: true).first)
        #expect(descent.lengthMeters == 400)
        #expect(abs(descent.grade + 0.08) < 0.001)
    }

    @Test("neighbouring readings in one zone are filled as one stretch; flat ground and pauses aren't filled")
    func fills() throws {
        let altitudes = Array(repeating: 10.0, count: 21) + (1...20).map { 10 + Double($0) * 0.8 }
        let elevation = try #require(make(activity(samples(altitudes), speed: steady(41))))
        let fills = elevation.fills
        #expect(!fills.isEmpty && fills.count < 6)
        #expect(fills.allSatisfy { $0.zone.color != nil && $0.points.count > 1 })
        #expect(fills.last?.points.last == elevation.points.last)

        let paused = try #require(make(activity(samples(altitudes, pauseAfter: 30), speed: steady(41))))
        #expect(paused.fills.allSatisfy { Set($0.points.map(\.segment)).count == 1 })
    }

    @Test("the highlighted row is named as the table numbers it")
    func spokenHighlight() throws {
        // Typed step by step: the one expression was too much for the compiler on CI.
        let up: [Double] = (0...60).map { (step: Int) -> Double in 10 + Double(step) * 0.8 }
        let down: [Double] = (1...60).map { (step: Int) -> Double in 58 - Double(step) * 0.8 }
        let altitudes: [Double] = up + down
        let elevation = try #require(make(activity(samples(altitudes), speed: steady(121))))
        #expect(elevation.climbs.count == 1 && elevation.descents.count == 1)
        #expect(elevation.spokenHighlight(ofClimb: 0) == ", climb 1 highlighted")
        #expect(elevation.spokenHighlight(ofClimb: 1) == ", downhill 1 highlighted")
        #expect(elevation.spokenHighlight(ofClimb: 2).isEmpty && elevation.spokenHighlight(ofClimb: nil).isEmpty)
        #expect(elevation.span(ofClimb: 1) == elevation.descents.first?.span)
        #expect(elevation.span(ofClimb: 2) == nil)
    }

    @Test("too short, too low or too gentle is no climb")
    func noClimb() {
        #expect(climbs([(150, 15)]).isEmpty)
        #expect(climbs([(300, 9)]).isEmpty)
        #expect(climbs([(2000, 40)]).isEmpty)
        #expect(climbs([(500, -30)]).isEmpty)
    }

    @Test("a descent is a climb turned over, from 5 % on")
    func descents() throws {
        let found = climbs([(500, 0), (400, -24), (500, 0), (400, 24)], down: true)
        let descent = try #require(found.first)
        #expect(found.count == 1)
        #expect(descent.isDescent)
        #expect(descent.startMeters == 500 && descent.lengthMeters == 400)
        #expect(abs(descent.heightMeters - 24) < 0.001)
        #expect(abs(descent.grade + 0.06) < 0.001)
        #expect(abs((descent.heights.first ?? 0) - 24) < 0.001 && abs(descent.heights.last ?? 1) < 0.001)
        #expect(descent.grades.allSatisfy { abs($0 + 0.06) < 0.001 })
        // 4 % up is a climb; 4 % down is no descent.
        #expect(climbs([(400, -16)], down: true).isEmpty)
        #expect(climbs([(400, 16)]).count == 1)
    }

    @Test("the climbs are listed hardest first; without speed there are none")
    func severity() throws {
        // 400 m at 4 %, down, then 300 m at 8 %: the later, steeper one is harder.
        let flat = Array(repeating: 10.0, count: 5)
        let gentle = (1...40).map { 10 + Double($0) * 0.4 }
        let down = (1...40).map { 26 - Double($0) * 0.4 }
        let steep = (1...30).map { 10 + Double($0) * 0.8 }
        let meters = flat + gentle + down + steep
        let elevation = try #require(make(activity(samples(meters), speed: steady(meters.count))))
        #expect(elevation.climbs.map { Int($0.heightMeters.rounded()) } == [24, 16])
        #expect(try #require(make(activity(samples(meters)))).climbs.isEmpty)
    }

    @Test("climbs and descents have zone bounds of their own")
    func zoneBounds() {
        let grades = [0, 0.029, 0.03, 0.06, 0.1, 0.15, 0.4, -0.049, -0.05, -0.1, -0.15, -0.2]
        #expect(grades.map { ActivityGradeZone(grade: $0) } == [
            .gentle, .gentle, .moderateClimb, .steepClimb, .verySteepClimb, .extremeClimb, .extremeClimb,
            .gentle, .moderateDescent, .steepDescent, .verySteepDescent, .extremeDescent,
        ])
        #expect(ActivityGradeZone.gentle.rangeText == "−5 to 3 %")
        #expect(ActivityGradeZone.steepClimb.rangeText == "6–10 %")
        #expect(ActivityGradeZone.extremeClimb.rangeText == "> 15 %")
        #expect(ActivityGradeZone.steepDescent.rangeText == "−10 to −15 %")
        #expect(ActivityGradeZone.extremeDescent.rangeText == "> −20 %")
    }

    @Test("the distance and time in each zone add up to what was run; without speed there are none")
    func zoneTotals() throws {
        // 200 m flat, 200 m up at 5 %, 200 m down at 8 %.
        let flat = Array(repeating: 10.0, count: 21)
        let up = (1...20).map { 10 + Double($0) * 0.5 }
        let down = (1...20).map { 20 - Double($0) * 0.8 }
        let elevation = try #require(make(activity(samples(flat + up + down), speed: steady(61))))
        let totals = Dictionary(uniqueKeysWithValues: elevation.zones.map { ($0.zone, $0) })
        #expect(elevation.zones.count == ActivityGradeZone.allCases.count)
        #expect(elevation.zones.first?.zone == .extremeClimb)
        #expect(abs(elevation.zones.reduce(0) { $0 + $1.meters } - 600) < 1)
        #expect(abs(elevation.zones.reduce(0) { $0 + $1.seconds } - 300) < 1)
        // The bounds blur by half the 50 m window.
        #expect(abs(try #require(totals[.moderateClimb]).meters - 200) <= 30)
        #expect(abs(try #require(totals[.moderateDescent]).meters - 200) <= 30)
        #expect(try #require(totals[.steepClimb]).meters == 0)
        #expect(try #require(make(activity(samples(flat)))).zones.isEmpty)
    }

    @Test("the details grid says the ascent and the median elevation")
    func gridFigures() {
        let viewModel = ActivityDetailViewModel(
            activity: activity(samples([10, 20, 30])), athlete: .fixture())
        let figures = viewModel.figures(distanceSystem: .metric)
        #expect(figures.first { $0.kind == .medianElevation }?.value == "20 m")
        #expect(figures.contains { $0.kind == .ascent } == false)
    }
}

@Suite("ActivityRoutePositions")
struct ActivityRoutePositionsTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func point(_ second: Double, latitude: Double) -> TrackPoint {
        TrackPoint(latitude: latitude, longitude: 5, elevation: nil, time: start.addingTimeInterval(second))
    }

    private func positions(_ points: [TrackPoint], starts: [Int] = [0]) throws -> ActivityRoutePositions {
        ActivityRoutePositions(route: try Route(points: points, segmentStarts: starts))
    }

    private func latitude(_ positions: ActivityRoutePositions, _ second: Double) -> Double? {
        positions.coordinate(at: start.addingTimeInterval(second))?.latitude
    }

    @Test("between two fixes the position lies between them")
    func interpolates() throws {
        let positions = try positions([point(0, latitude: 52), point(10, latitude: 53), point(20, latitude: 55)])
        #expect(latitude(positions, 5) == 52.5)
        #expect(latitude(positions, 10) == 53)
        #expect(latitude(positions, 15) == 54)
        #expect(latitude(positions, -2) == 52)
        #expect(latitude(positions, 22) == 55)
        #expect(latitude(positions, 60) == nil)
    }

    @Test("a pause within a recording has no position")
    func pause() throws {
        let positions = try positions([point(0, latitude: 52), point(10, latitude: 53), point(200, latitude: 54)])
        #expect(latitude(positions, 100) == nil)
        #expect(latitude(positions, 200) == 54)
    }

    @Test("a joined activity looks in each piece, with nothing between them")
    func pieces() throws {
        let positions = try positions(
            [point(0, latitude: 52), point(10, latitude: 53), point(100, latitude: 60), point(110, latitude: 61)],
            starts: [0, 2])
        #expect(latitude(positions, 105) == 60.5)
        #expect(latitude(positions, 50) == nil)
    }

    @Test("a picked stretch has the fixes inside it, with its ends between the fixes either side (MAC-112)")
    func stretch() throws {
        let positions = try positions(
            [point(0, latitude: 52), point(10, latitude: 53), point(20, latitude: 55), point(30, latitude: 56)])
        let latitudes = positions.coordinates(from: start.addingTimeInterval(5), to: start.addingTimeInterval(25))
            .map(\.latitude)
        #expect(latitudes == [52.5, 53, 55, 55.5])
        #expect(positions.coordinates(from: start.addingTimeInterval(100), to: start.addingTimeInterval(200)).isEmpty)
    }

    @Test("fixes without a time give no position")
    func untimed() throws {
        let points = [TrackPoint(latitude: 52, longitude: 5), TrackPoint(latitude: 53, longitude: 5)]
        #expect(latitude(try positions(points), 0) == nil)
    }
}

@Suite("SeriesBackfill")
struct SeriesBackfillTests {
    private struct Reader: WorkoutSeriesReading {
        func series(ofWorkouts ids: [UUID]) async throws -> [UUID: WorkoutSeries] { [:] }
    }

    private func result(updated: Int, remaining: Int) -> SeriesBackfillResult {
        var result = SeriesBackfillResult()
        result.updated = updated
        result.remaining = remaining
        return result
    }

    @Test("elevation first without a reader, in batches until nothing remains, then cadence")
    func batches() async {
        var calls: [Bool] = []
        var left = 2
        let updated = await SeriesBackfill.run(reader: Reader()) { reader, limit in
            #expect(limit == SeriesBackfill.batch)
            calls.append(reader != nil)
            if reader == nil { left -= 1 }
            return result(updated: 1, remaining: reader == nil ? left : 0)
        }
        #expect(calls == [false, false, true])
        // Reported so the app offers the changed workouts to the Mac (IOS-128).
        #expect(updated == 3)
    }

    @Test("a pass that changes nothing ends its round, and a failure doesn't stop the next")
    func stops() async {
        struct Failure: Error {}
        var calls = 0
        await SeriesBackfill.run(reader: Reader()) { reader, _ in
            calls += 1
            if reader == nil { throw Failure() }
            return result(updated: 0, remaining: 5)
        }
        #expect(calls == 2)
        #expect(await SeriesBackfill.run(reader: Reader()) { _, _ in result(updated: 0, remaining: 0) } == 0)
    }
}
