import Foundation

/// A climb or a descent of an activity (IOS-130): a stretch long, high and steep enough to be called one.
public struct ActivityClimb: Equatable, Sendable {
    /// Whether it goes down.
    public let isDescent: Bool
    /// The distance covered before it began.
    public let startMeters: Double
    /// Its horizontal length.
    public let lengthMeters: Double
    /// The height between its foot and its top: what a climb gains, or a descent drops.
    public let heightMeters: Double
    /// The time it took, in seconds, without the pauses on it.
    public let seconds: TimeInterval
    /// Where on the activity's time axis it lies, in seconds since the start.
    public let span: ClosedRange<TimeInterval>
    /// Its shape, for the small drawing in the table: the height above its lowest end at ``shapeSteps`` + 1 equal steps of
    /// distance.
    public let heights: [Double]
    /// The grade of each of those steps, negative going down, taken over at least ``ActivityElevation/gradeWindow`` metres.
    public let grades: [Double]

    static let shapeSteps = 24

    /// The heights and grades of the climb from `foot` to `top`.
    private static func shape(of profile: Profile, foot: Int, top: Int) -> (heights: [Double], grades: [Double]) {
        let distances = profile.distances[foot...top], altitudes = profile.altitudes[foot...top]
        let start = distances[foot], length = distances[top] - start
        func altitude(at distance: Double) -> Double {
            guard let index = distances.firstIndex(where: { $0 >= distance }) else { return altitudes[top] }
            guard index > foot, distances[index] > distance else { return altitudes[index] }
            let share = (distance - distances[index - 1]) / (distances[index] - distances[index - 1])
            return altitudes[index - 1] + (altitudes[index] - altitudes[index - 1]) * share
        }
        let step = length / Double(shapeSteps)
        let window = max(step, ActivityElevation.gradeWindow)
        return (
            (0...shapeSteps).map { altitude(at: start + Double($0) * step) - altitudes[foot] },
            (0..<shapeSteps).map {
                let middle = start + (Double($0) + 0.5) * step
                let from = max(middle - window / 2, start), to = min(middle + window / 2, start + length)
                return (altitude(at: to) - altitude(at: from)) / (to - from)
            })
    }

    /// The average grade, as a fraction (0.05 is 5 %), negative going down.
    public var grade: Double { lengthMeters > 0 ? (isDescent ? -1 : 1) * heightMeters / lengthMeters : 0 }
    /// How hard it is: the height weighted by how steep it was gained, so of two climbs of one height the shorter
    /// counts for more.
    public var severity: Double { heightMeters * abs(grade) }

    /// The shortest climb, in metres of distance.
    public static let minimumLength = 200.0
    /// The least height a climb gains, or a descent drops.
    public static let minimumHeight = 10.0
    /// The least average grade of a climb, so a long false flat isn't one.
    public static let minimumGrade = 0.03
    /// The least average grade of a descent: steeper than a climb's, since the legs notice a slope down later. Both are
    /// where the moderate grade zones begin.
    public static let minimumDescentGrade = 0.05
    /// A fall of more than this ends a climb (and a rise a descent); a smaller dip is part of it.
    static let allowedDip = 5.0
    /// A climb's foot and top are cut back to where it rises at least this steeply, leaving out the flat before and after.
    static let trimGrade = 0.02

    /// A profile's readings: how far and how long had been run, and how high it was there.
    struct Profile {
        var distances: [Double] = []
        var altitudes: [Double] = []
        /// Seconds run, a clock that stands still in a pause.
        var times: [TimeInterval] = []
        /// Seconds since the activity began.
        var elapsed: [TimeInterval] = []
    }

    /// The climbs in `profile`, in the order they were run.
    static func climbs(in profile: Profile) -> [ActivityClimb] {
        rises(in: profile, minimumGrade: minimumGrade)
    }

    /// The descents in `profile`, in the order they were run: the climbs of the profile turned upside down.
    static func descents(in profile: Profile) -> [ActivityClimb] {
        var mirrored = profile
        mirrored.altitudes = profile.altitudes.map { -$0 }
        return rises(in: mirrored, minimumGrade: minimumDescentGrade).map {
            ActivityClimb(
                isDescent: true, startMeters: $0.startMeters, lengthMeters: $0.lengthMeters,
                heightMeters: $0.heightMeters, seconds: $0.seconds, span: $0.span,
                heights: zip(repeatElement($0.heightMeters, count: $0.heights.count), $0.heights).map { $0 - $1 },
                grades: $0.grades.map { -$0 })
        }
    }

    private static func rises(in profile: Profile, minimumGrade: Double) -> [ActivityClimb] {
        let altitudes = profile.altitudes
        guard altitudes.count > 1 else { return [] }
        var climbs: [ActivityClimb] = []
        // Rises: from a low to the highest reading reached before falling back by more than `allowedDip`.
        var low = 0, high = 0
        for index in altitudes.indices.dropFirst() {
            if altitudes[index] > altitudes[high] {
                high = index
            } else if altitudes[high] - altitudes[index] > allowedDip || altitudes[index] <= altitudes[low] {
                climbs += trimmed(low...high, profile, minimumGrade: minimumGrade)
                low = index
                high = index
            }
        }
        return climbs + trimmed(low...high, profile, minimumGrade: minimumGrade)
    }

    /// The climbs within a rise: the part that gains most above `trimGrade`, then the same in what is left before and
    /// after it, since a long flat step separates two climbs.
    private static func trimmed(
        _ range: ClosedRange<Int>, _ profile: Profile, minimumGrade: Double
    ) -> [ActivityClimb] {
        guard range.count > 1 else { return [] }
        let distances = profile.distances, altitudes = profile.altitudes
        /// The part of the range that gains most above a slope of `trim`.
        func steepPart(above trim: Double) -> (foot: Int, top: Int)? {
            func excess(_ index: Int) -> Double { altitudes[index] - trim * distances[index] }
            var lowest = range.lowerBound
            var foot = range.lowerBound, top = range.lowerBound
            var best = 0.0
            for index in range {
                if excess(index) <= excess(lowest) { lowest = index }
                if excess(index) - excess(lowest) > best {
                    best = excess(index) - excess(lowest)
                    foot = lowest
                    top = index
                }
            }
            return top > foot && distances[top] > distances[foot] ? (foot, top) : nil
        }
        guard var (foot, top) = steepPart(above: trimGrade) else { return [] }
        // A long gentle lead-in or tail, steeper than the trim, can pull the average under the limit and would take the
        // climb with it: cut it back to the limit itself, which leaves a part that is at least that steep.
        if (altitudes[top] - altitudes[foot]) / (distances[top] - distances[foot]) < minimumGrade {
            guard let steeper = steepPart(above: minimumGrade) else { return [] }
            (foot, top) = steeper
        }
        let shape = shape(of: profile, foot: foot, top: top)
        let climb = ActivityClimb(
            isDescent: false, startMeters: distances[foot], lengthMeters: distances[top] - distances[foot],
            heightMeters: altitudes[top] - altitudes[foot], seconds: profile.times[top] - profile.times[foot],
            span: profile.elapsed[foot]...max(profile.elapsed[foot], profile.elapsed[top]),
            heights: shape.heights, grades: shape.grades)
        let isClimb = climb.lengthMeters >= minimumLength && climb.heightMeters >= minimumHeight && climb.grade >= minimumGrade
        return trimmed(range.lowerBound...foot, profile, minimumGrade: minimumGrade)
            + (isClimb ? [climb] : [])
            + trimmed(top...range.upperBound, profile, minimumGrade: minimumGrade)
    }
}
