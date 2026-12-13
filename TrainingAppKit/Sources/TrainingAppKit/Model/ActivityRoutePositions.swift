import Foundation
import GeoCore
import Tracks

/// Where the athlete was at a moment, for the marker that follows a chart (IOS-130): the elevation samples carry only
/// a time, so it is looked up in the route.
struct ActivityRoutePositions {
    private struct Fix {
        let time: Date
        let coordinate: Coordinate
    }

    /// The route's recordings, each in time order: a joined activity has one per piece.
    private let stretches: [[Fix]]

    /// A longer silence than this between two fixes is a pause or a lost signal: there is no position in it.
    static let gap: TimeInterval = 30
    /// How far past a stretch's ends its first or last fix still holds.
    private static let reach: TimeInterval = 5

    init(route: Route) {
        let starts = route.segmentStarts + [route.points.count]
        stretches = zip(starts, starts.dropFirst()).compactMap { start, end in
            let fixes = route.points[start..<end]
                .compactMap { point in point.time.map { Fix(time: $0, coordinate: point.coordinate) } }
                .sorted { $0.time < $1.time }
            return fixes.isEmpty ? nil : fixes
        }
    }

    /// The position at `time`, between the fixes either side of it; `nil` where the route says nothing.
    func coordinate(at time: Date) -> Coordinate? {
        for fixes in stretches {
            guard let first = fixes.first, let last = fixes.last,
                  time >= first.time.addingTimeInterval(-Self.reach), time <= last.time.addingTimeInterval(Self.reach)
            else { continue }
            if time <= first.time { return first.coordinate }
            if time >= last.time { return last.coordinate }
            // The first fix at or after `time`.
            var low = 0, high = fixes.count - 1
            while low < high {
                let middle = (low + high) / 2
                if fixes[middle].time < time { low = middle + 1 } else { high = middle }
            }
            let after = fixes[low], before = fixes[low - 1]
            let span = after.time.timeIntervalSince(before.time)
            guard span > 0 else { return after.coordinate }
            guard span <= Self.gap else { return nil }
            let share = time.timeIntervalSince(before.time) / span
            return Coordinate(
                latitude: before.coordinate.latitude + (after.coordinate.latitude - before.coordinate.latitude) * share,
                longitude: before.coordinate.longitude + (after.coordinate.longitude - before.coordinate.longitude) * share)
        }
        return nil
    }

    /// The fixes from `start` to `end`, in time order.
    func fixCoordinates(from start: Date, to end: Date) -> [Coordinate] {
        stretches.flatMap { fixes in fixes.filter { $0.time >= start && $0.time <= end }.map(\.coordinate) }
    }
}
