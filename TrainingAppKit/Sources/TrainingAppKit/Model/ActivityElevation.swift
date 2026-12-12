import Foundation
import TrainingCore

/// The elevation card and its detail screen (IOS-130): the altitude over time, with the climb, descent, lowest,
/// median and highest altitude and the climbs worked out from the route, and the Watch's own climb and descent to compare them with.
public struct ActivityElevation: Equatable, Sendable {
    /// One reading of the line.
    public struct Point: Equatable, Sendable {
        /// Seconds since the activity began.
        public let elapsed: TimeInterval
        /// Altitude above sea level.
        public let meters: Double
        /// Which unbroken stretch the point belongs to: a pause starts a new one.
        public let segment: Int
        /// The grade around the reading, as a fraction, over ``gradeWindow`` metres within its stretch; 0 where the
        /// distance isn't known.
        public var grade: Double = 0
    }

    /// The readings in order, averaged down to at most ``ActivityChartData/maximumPoints``.
    public let points: [Point]
    /// The charts' time axis runs from 0 to this.
    public let duration: TimeInterval
    /// Climb, descent, lowest and highest point, from the route's altitude.
    public let stats: ElevationStats
    /// The altitude half of the samples lie under.
    public let medianMeters: Double
    /// The climbs, hardest first; empty without any, or without speed samples to say how far was covered.
    public let climbs: [ActivityClimb]
    /// The descents, likewise.
    public let descents: [ActivityClimb]
    /// The grade, as a fraction, around `elapsed` seconds into the activity: that of the nearest reading when it is
    /// within half a minute, or within a bucket of the line on a long activity, whose points lie further apart; else
    /// `nil` (IOS-152). Across a pause, where the nearest reading may be of another stretch, only a reading within ten
    /// seconds counts.
    func grade(atElapsed elapsed: TimeInterval) -> Double? {
        var low = 0, high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].elapsed < elapsed { low = middle + 1 } else { high = middle }
        }
        let best = [low - 1, low].filter { points.indices.contains($0) }
            .min { abs(points[$0].elapsed - elapsed) < abs(points[$1].elapsed - elapsed) }
        guard let best else { return nil }
        // The line has at most `maximumPoints` readings, so one reading stands for `duration / maximumPoints` seconds.
        let reach = max(30, duration / Double(ActivityChartData.maximumPoints))
        let crossesPause = low > 0 && low < points.count && points[low - 1].segment != points[low].segment
        guard abs(points[best].elapsed - elapsed) <= (crossesPause ? min(reach, 10) : reach) else { return nil }
        return points[best].grade
    }

    /// The distance and time in each grade zone, steepest climb first and steepest descent last, all nine zones;
    /// empty without speed samples.
    public let zones: [ActivityGradeZoneTotal]
    /// The Watch's own climb and descent, from its barometer; `nil` when it wrote neither.
    public let recorded: RecordedElevation?
    /// The silence, in seconds, longer than which there is no reading.
    let gap: TimeInterval

    /// A stretch of the line filled in one colour: neighbouring readings in the same grade zone.
    struct Fill: Equatable, Identifiable {
        /// The index of its first reading in ``ActivityElevation/points``.
        let id: Int
        let zone: ActivityGradeZone
        var points: [Point]
    }

    /// The fill under the line, one piece for each stretch in a zone with a colour, so the chart draws no more series
    /// than the grade changes zones.
    var fills: [Fill] {
        var fills: [Fill] = []
        for index in points.indices.dropFirst() {
            let (from, to) = (points[index - 1], points[index])
            guard from.segment == to.segment else { continue }
            let zone = ActivityGradeZone(grade: (from.grade + to.grade) / 2)
            if zone.color == nil { continue }
            if let last = fills.last, last.zone == zone, last.points.last == from {
                fills[fills.count - 1].points.append(to)
            } else {
                fills.append(Fill(id: index - 1, zone: zone, points: [from, to]))
            }
        }
        return fills
    }

    /// How far past a stretch's first or last reading still counts as in it: half a sample window, rounded up.
    private static let reach: TimeInterval = 5

    /// The horizontal distance, in metres, a grade is taken over: shorter reads the altitude's noise as grade.
    static let gradeWindow = 50.0
    /// The least distance a grade is read from.
    static let gradeStep = 10.0

    /// The elevation of `activity`, or `nil` without enough samples to draw: none worked out yet, or none at all, as
    /// for an indoor activity.
    ///
    /// - Parameters:
    ///   - activity: The completed activity.
    ///   - duration: Where the other charts' time axis ends, so they line up.
    ///   - track: The distance over time, which the grades are taken over.
    static func make(activity: Activity, duration: TimeInterval, track: ActivityDistanceTrack) -> ActivityElevation? {
        let samples = (activity.elevationSamples ?? [])
            .filter { $0.meters.isFinite && $0.time >= activity.start }
            .sorted { $0.time < $1.time }
        guard samples.count > 1, let stats = activity.elevation ?? ElevationStats(samples: samples) else { return nil }
        let elapsed = samples.map { $0.time.timeIntervalSince(activity.start) }
        let gap = ActivityChartData.gapThreshold(ofElapsed: elapsed)
        let end = max(duration, elapsed[elapsed.count - 1])

        let bucket = max(end / Double(ActivityChartData.maximumPoints), 1)
        var points: [Point] = []
        var segment = 0
        var bucketIndex = Int(elapsed[0] / bucket)
        var elapsedSum = 0.0, metersSum = 0.0, count = 0
        func flush() {
            guard count > 0 else { return }
            points.append(Point(elapsed: elapsedSum / Double(count), meters: metersSum / Double(count), segment: segment))
            elapsedSum = 0
            metersSum = 0
            count = 0
        }
        for (index, sample) in samples.enumerated() {
            if index > 0, elapsed[index] - elapsed[index - 1] > gap {
                flush()
                segment += 1
            }
            let next = Int(elapsed[index] / bucket)
            if next != bucketIndex {
                flush()
                bucketIndex = next
            }
            elapsedSum += elapsed[index]
            metersSum += sample.meters
            count += 1
        }
        flush()
        let stretches = stretches(elapsed: elapsed, meters: samples.map(\.meters), gap: gap, track: track)
        for index in points.indices {
            guard stretches.indices.contains(points[index].segment),
                  let distance = track.meters(atElapsed: points[index].elapsed)
            else { continue }
            points[index].grade = stretches[points[index].segment].grade(around: distance)
        }
        let profiles = profiles(of: stretches)
        let recorded = activity.recordedElevation.flatMap { $0.gainMeters == nil && $0.lossMeters == nil ? nil : $0 }
        return ActivityElevation(
            points: points, duration: end, stats: stats, medianMeters: median(samples.map(\.meters)) ?? stats.minMeters,
            climbs: profiles.flatMap(ActivityClimb.climbs(in:)).sorted { $0.severity > $1.severity },
            descents: profiles.flatMap(ActivityClimb.descents(in:)).sorted { $0.severity > $1.severity },
            zones: zones(of: stretches),
            recorded: recorded,
            gap: max(gap, bucket * 2))
    }

    /// The altitude against the distance, for one stretch between pauses; a course is one stretch
    /// (``CourseElevation``, IOS-157).
    struct Stretch {
        var distances: [Double] = []
        var altitudes: [Double] = []
        /// Seconds since the activity began.
        var elapsed: [TimeInterval] = []

        /// The altitude at `distance`, held at the ends.
        func altitude(at distance: Double) -> Double {
            // The first sample at or past `distance`.
            var low = 0, high = distances.count - 1
            while low < high {
                let middle = (low + high) / 2
                if distances[middle] < distance { low = middle + 1 } else { high = middle }
            }
            guard low > 0, distances[low] > distance else { return altitudes[low] }
            let share = (distance - distances[low - 1]) / (distances[low] - distances[low - 1])
            return altitudes[low - 1] + (altitudes[low] - altitudes[low - 1]) * share
        }

        /// The grade over the ``gradeWindow`` around `distance`, cut off at the stretch's ends; 0 for less than
        /// ``gradeStep`` metres, too little to say.
        func grade(around distance: Double) -> Double {
            guard let start = distances.first, let end = distances.last else { return 0 }
            let from = max(distance - gradeWindow / 2, start), to = min(distance + gradeWindow / 2, end)
            guard to - from >= gradeStep else { return 0 }
            return (altitude(at: to) - altitude(at: from)) / (to - from)
        }
    }

    /// One per stretch between pauses, in the order of the points' segments.
    private static func stretches(
        elapsed: [TimeInterval], meters: [Double], gap: TimeInterval, track: ActivityDistanceTrack
    ) -> [Stretch] {
        var stretches = [Stretch()]
        for index in elapsed.indices {
            if index > 0, elapsed[index] - elapsed[index - 1] > gap { stretches.append(Stretch()) }
            guard let distance = track.meters(atElapsed: elapsed[index]) else { continue }
            stretches[stretches.count - 1].distances.append(distance)
            stretches[stretches.count - 1].altitudes.append(meters[index])
            stretches[stretches.count - 1].elapsed.append(elapsed[index])
        }
        return stretches
    }

    /// The profiles to look for climbs and descents in: the stretches taken together, so a stop doesn't cut one in two. Where the altitude
    /// jumps over a pause, as between the pieces of a joined activity, they are looked at apart.
    static func profiles(of stretches: [Stretch]) -> [ActivityClimb.Profile] {
        var profiles: [ActivityClimb.Profile] = []
        var clock: TimeInterval = 0
        for stretch in stretches where !stretch.distances.isEmpty {
            let times = stretch.elapsed.map { clock + $0 - stretch.elapsed[0] }
            clock = times[times.count - 1]
            if let end = profiles.last?.altitudes.last,
               abs(stretch.altitudes[0] - end) <= ActivityClimb.allowedDip {
                profiles[profiles.count - 1].distances += stretch.distances
                profiles[profiles.count - 1].altitudes += stretch.altitudes
                profiles[profiles.count - 1].times += times
                profiles[profiles.count - 1].elapsed += stretch.elapsed
            } else {
                profiles.append(.init(distances: stretch.distances, altitudes: stretch.altitudes, times: times, elapsed: stretch.elapsed))
            }
        }
        return profiles
    }

    /// What was run in each zone, each piece between two readings in the zone of the grade around its middle.
    static func zones(of stretches: [Stretch]) -> [ActivityGradeZoneTotal] {
        var meters: [ActivityGradeZone: Double] = [:]
        var seconds: [ActivityGradeZone: TimeInterval] = [:]
        for stretch in stretches {
            for index in stretch.distances.indices.dropFirst() {
                let (from, to) = (stretch.distances[index - 1], stretch.distances[index])
                let zone = ActivityGradeZone(grade: stretch.grade(around: (from + to) / 2))
                meters[zone, default: 0] += to - from
                seconds[zone, default: 0] += stretch.elapsed[index] - stretch.elapsed[index - 1]
            }
        }
        guard !seconds.isEmpty else { return [] }
        return ActivityGradeZone.allCases.reversed().map {
            ActivityGradeZoneTotal(zone: $0, meters: meters[$0] ?? 0, seconds: seconds[$0] ?? 0)
        }
    }

    /// The middle value, or the mean of the middle two; `nil` for none.
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// The reading at `elapsed`: the closest one, or `nil` in a pause or outside what was recorded.
    func point(at elapsed: TimeInterval) -> Point? {
        guard let nearest = points.min(by: { abs($0.elapsed - elapsed) < abs($1.elapsed - elapsed) }) else { return nil }
        if abs(nearest.elapsed - elapsed) <= Self.reach { return nearest }
        // Between two readings of one stretch.
        let isInside = zip(points, points.dropFirst()).contains {
            $0.segment == $1.segment && ($0.elapsed...$1.elapsed).contains(elapsed)
        }
        return isInside ? nearest : nil
    }

    /// The altitude axis, in metres or feet as `system` writes them: the readings with some room, rounded outwards
    /// to tens, and at least ``minimumSpan`` metres tall, so a flat run doesn't look hilly.
    func yDomain(in system: DistanceSystem) -> ClosedRange<Double> {
        Self.yDomain(of: points.map(\.meters), in: system)
    }

    /// The altitude axis for altitudes `values`, as ``yDomain(in:)`` describes; a course's chart uses it too.
    static func yDomain(of values: [Double], in system: DistanceSystem) -> ClosedRange<Double> {
        var low = values.min() ?? 0
        var high = values.max() ?? 0
        let short = Self.minimumSpan - (high - low)
        if short > 0 {
            low -= short / 2
            high += short / 2
        }
        let lower = (Self.plotted(low, in: system) / 10).rounded(.down) * 10
        let upper = (Self.plotted(high, in: system) / 10).rounded(.up) * 10
        return lower...max(upper, lower + 10)
    }

    static let minimumSpan = 30.0

    /// `meters` in the unit the chart plots.
    static func plotted(_ meters: Double, in system: DistanceSystem) -> Double {
        system == .metric ? meters : meters / 0.3048
    }
}
