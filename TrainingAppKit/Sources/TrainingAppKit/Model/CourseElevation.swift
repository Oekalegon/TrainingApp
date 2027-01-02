import Foundation
import TrainingCore

/// The elevation of a ``Course`` (IOS-157): the altitude against the distance, for the Elevation card and its detail
/// screen of a planned workout or race, with the same figures, climbs, descents and grade zones as a done workout's
/// (``ActivityElevation``), but no time: a course hasn't been run yet.
public struct CourseElevation: Equatable, Sendable {
    /// One reading of the line.
    public struct Point: Equatable, Sendable {
        /// The distance along the course, in metres.
        public let distance: Double
        /// Altitude above sea level, in metres.
        public let meters: Double
        /// The grade around the reading, as a fraction, over ``GradeSeries/window`` metres.
        public let grade: Double
    }

    /// The readings in order, averaged down to at most ``ActivityChartData/maximumPoints``.
    public let points: [Point]
    /// The course's length in metres; the chart's distance axis runs from 0 to this.
    public let distanceMeters: Double
    /// Climb, descent, lowest and highest point.
    public let stats: ElevationStats
    /// The average grade of the parts going up (APP-85), a fraction; `nil` for a course that hardly goes up. Taken over
    /// the uphill parts only, so that the way down of a loop or an up-and-down course doesn't cancel the way up.
    public let uphillGrade: Double?
    /// The average grade of the parts going down, a negative fraction, likewise.
    public let downhillGrade: Double?
    /// The altitude half of the course's points lie under.
    public let medianMeters: Double
    /// The climbs, hardest first. Their ``ActivityClimb/span`` is in metres along the course, the chart's axis; their
    /// ``ActivityClimb/seconds`` mean nothing here, so the table leaves out its pace column.
    public let climbs: [ActivityClimb]
    /// The descents, likewise.
    public let descents: [ActivityClimb]
    /// The distance in each grade zone, steepest climb first and steepest descent last, all nine zones; their seconds
    /// mean nothing here, so the table leaves out its time column.
    public let zones: [ActivityGradeZoneTotal]

    /// The fill under the line, one piece for each stretch in a zone with a colour; worked out once, as the chart
    /// draws it at every redraw.
    let fills: [Fill]

    /// The elevation of `course`, or `nil` when it can't be drawn: fewer than two points, or a point without a height
    /// (a drawn course, or a GPX file without heights, until heights are looked up, IOS-163).
    ///
    /// It goes over every point of the course, tens of thousands for a long GPX track, so a screen works it out once
    /// for a course (and again only when the course changes), never in `body`.
    public static func make(course: Course) -> CourseElevation? {
        guard course.hasElevation else { return nil }
        let valid = course.points.filter(\.hasValidCoordinate)
        guard valid.count > 1 else { return nil }
        var distances = [0.0]
        for index in valid.indices.dropFirst() {
            distances.append(distances[index - 1] + valid[index - 1].distance(to: valid[index]))
        }
        let altitudes = valid.compactMap(\.altitude)
        let length = distances[distances.count - 1]
        guard length > 0 else { return nil }

        // ElevationStats counts a climb or descent between turning points and splits at a silence of over a minute;
        // one sample a second, whatever the distance between points, keeps the course in one piece.
        let origin = Date(timeIntervalSinceReferenceDate: 0)
        let samples = altitudes.enumerated().map {
            ElevationSample(time: origin.addingTimeInterval(TimeInterval($0.offset)), meters: $0.element)
        }
        guard let stats = ElevationStats(samples: samples) else { return nil }

        // One stretch, with the distance standing in for the time, so the climbs lie on the distance axis.
        let stretch = ActivityElevation.Stretch(distances: distances, altitudes: altitudes, elapsed: distances)
        let profiles = ActivityElevation.profiles(of: [stretch])
        let points = buckets(distances: distances, altitudes: altitudes, length: length).map {
            Point(distance: $0.distance, meters: $0.meters, grade: stretch.grade(around: $0.distance))
        }
        let grades = averageGrades(of: stretch)
        return CourseElevation(
            points: points,
            distanceMeters: length,
            stats: stats,
            uphillGrade: grades.uphill,
            downhillGrade: grades.downhill,
            medianMeters: ActivityElevation.median(altitudes) ?? stats.minMeters,
            climbs: profiles.flatMap(ActivityClimb.climbs(in:)).sorted { $0.severity > $1.severity },
            descents: profiles.flatMap(ActivityClimb.descents(in:)).sorted { $0.severity > $1.severity },
            zones: ActivityElevation.zones(of: [stretch]),
            fills: fills(of: points))
    }

    /// The grade, as a fraction, from which ground counts as going up or down for the average grades: below it is
    /// flat, where a wobble in the heights would otherwise dilute them.
    static let slopeThreshold = 0.01

    /// The mean grade, over the distance, of the parts of `stretch` going up, and of those going down, by at least
    /// ``slopeThreshold``; each `nil` for less than ``GradeSeries/window`` metres of them.
    private static func averageGrades(of stretch: GradeSeries.Stretch) -> (uphill: Double?, downhill: Double?) {
        var up = (meters: 0.0, rise: 0.0), down = (meters: 0.0, rise: 0.0)
        for (from, to) in zip(stretch.distances, stretch.distances.dropFirst()) {
            let grade = stretch.grade(around: (from + to) / 2)
            if grade >= slopeThreshold {
                up = (up.meters + to - from, up.rise + grade * (to - from))
            } else if grade <= -slopeThreshold {
                down = (down.meters + to - from, down.rise + grade * (to - from))
            }
        }
        func mean(_ sum: (meters: Double, rise: Double)) -> Double? {
            sum.meters >= GradeSeries.window ? sum.rise / sum.meters : nil
        }
        return (mean(up), mean(down))
    }

    /// "8.4 %" or "−7.2 %"; "–" without a grade.
    static func gradeText(_ grade: Double?, locale: Locale = .current) -> String {
        guard let grade else { return "–" }
        let percent = abs(grade * 100).formatted(.number.precision(.fractionLength(1)).locale(locale))
        return "\(grade < 0 ? "−" : "")\(percent) %"
    }

    /// The points averaged in equal stretches of distance, at most ``ActivityChartData/maximumPoints``.
    private static func buckets(
        distances: [Double], altitudes: [Double], length: Double
    ) -> [(distance: Double, meters: Double)] {
        let width = length / Double(ActivityChartData.maximumPoints)
        var result: [(distance: Double, meters: Double)] = []
        var bucket = -1, distanceSum = 0.0, metersSum = 0.0, count = 0
        func flush() {
            guard count > 0 else { return }
            result.append((distanceSum / Double(count), metersSum / Double(count)))
            distanceSum = 0
            metersSum = 0
            count = 0
        }
        for index in distances.indices {
            let next = min(Int(distances[index] / width), ActivityChartData.maximumPoints - 1)
            if next != bucket {
                flush()
                bucket = next
            }
            distanceSum += distances[index]
            metersSum += altitudes[index]
            count += 1
        }
        flush()
        return result
    }

    /// The rows of the climbs table: the climbs, then the descents.
    var listedClimbs: [ActivityClimb] { climbs + descents }

    /// Where the row at `index` of the table lies on the distance axis.
    func span(ofClimb index: Int?) -> ClosedRange<Double>? {
        index.flatMap { listedClimbs.indices.contains($0) ? listedClimbs[$0].span : nil }
    }

    /// The reading nearest `distance` metres along the course; `nil` without readings or outside the course.
    func point(atDistance distance: Double) -> Point? {
        guard (0...distanceMeters).contains(distance) else { return nil }
        var low = 0, high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].distance < distance { low = middle + 1 } else { high = middle }
        }
        return [low - 1, low].filter { points.indices.contains($0) }
            .min { abs(points[$0].distance - distance) < abs(points[$1].distance - distance) }
            .map { points[$0] }
    }

    /// A stretch of the line filled in one colour: neighbouring readings in the same grade zone.
    struct Fill: Equatable, Identifiable {
        /// The index of its first reading in ``CourseElevation/points``.
        let id: Int
        let zone: ActivityGradeZone
        var points: [Point]
    }

    /// The fill pieces of `points`: neighbouring readings in the same zone with a colour.
    private static func fills(of points: [Point]) -> [Fill] {
        var fills: [Fill] = []
        for index in points.indices.dropFirst() {
            let (from, to) = (points[index - 1], points[index])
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

    /// The altitude axis, as ``ActivityElevation/yDomain(in:)`` gives it.
    func yDomain(in system: DistanceSystem) -> ClosedRange<Double> {
        ActivityElevation.yDomain(of: points.map(\.meters), in: system)
    }

    /// "5.2 km, from 3 to 48 m, 120 m climbed".
    func spokenSummary(in system: DistanceSystem) -> String {
        let low = ActivityDetailViewModel.heightText(stats.minMeters, in: system)
        let high = ActivityDetailViewModel.heightText(stats.maxMeters, in: system)
        let gain = ActivityDetailViewModel.heightText(stats.gainMeters, in: system)
        return "\(ActivityDistanceTrack.axisText(meters: distanceMeters, in: system)), from \(low) to \(high), \(gain) climbed"
    }

    /// ", climb 2 highlighted", numbered as its row of the table; empty for no highlight.
    func spokenHighlight(ofClimb index: Int?) -> String {
        ActivityClimb.spokenHighlight(ofRow: index, climbCount: climbs.count, descentCount: descents.count)
    }
}
