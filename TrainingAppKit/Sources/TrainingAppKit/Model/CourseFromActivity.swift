import Foundation
import TrainingCore

/// A course made of a completed activity's track (IOS-164): to run it again, as a planned workout's or a race's course.
///
/// The course is a copy: its points are the route's, its heights the activity's, and its name the activity's as the
/// calendar shows it. Editing it later, or the activity, leaves the other alone. It is stored as a recorded line, like a
/// GPX file (``CourseSource/gpx``): it isn't drawn.
enum CourseFromActivity {
    /// The course of `routes`, the activity's own route or, for a joined activity, its parts' routes in order.
    ///
    /// - Parameters:
    ///   - elevation: The activity's heights over time. Where they reach, they are the course's heights, as the
    ///     activity's charts show them (from the barometer, where the GPS heights jump about); elsewhere a point keeps
    ///     its own height, or none.
    /// - Returns: `nil` when the routes have fewer than two points with a valid coordinate.
    static func course(
        named name: String, routes: [ActivityRoute], elevation: [ElevationSample]?, now: Date
    ) -> Course? {
        let samples = (elevation ?? []).sorted { $0.time < $1.time }
        let points = routes.sorted { ($0.points.first?.timestamp ?? .distantPast) < ($1.points.first?.timestamp ?? .distantPast) }
            .flatMap(\.points)
            .filter(\.hasValidCoordinate)
            .sorted { $0.timestamp < $1.timestamp }
            .map { point in
                CoursePoint(
                    latitude: point.latitude, longitude: point.longitude,
                    altitude: height(at: point.timestamp, in: samples) ?? point.altitude)
            }
        guard points.count >= 2 else { return nil }
        return Course(name: name, points: points, source: .gpx, modifiedAt: now)
    }

    /// The height at `time`, between the two samples round it; `nil` outside the samples.
    static func height(at time: Date, in samples: [ElevationSample]) -> Double? {
        guard let first = samples.first, let last = samples.last, time >= first.time, time <= last.time else { return nil }
        // The first sample at or after `time`.
        var low = 0, high = samples.count - 1
        while low < high {
            let middle = (low + high) / 2
            if samples[middle].time < time { low = middle + 1 } else { high = middle }
        }
        let after = samples[low]
        guard low > 0, after.time > time else { return after.meters }
        let before = samples[low - 1]
        let fraction = time.timeIntervalSince(before.time) / after.time.timeIntervalSince(before.time)
        return before.meters + (after.meters - before.meters) * fraction
    }

    /// The course of `activity`'s track, read from `model`: its own route, else its parts' (a joined activity).
    ///
    /// - Returns: `nil` when there is no route to make one of (an indoor workout, no GPS, no route on this device).
    static func make(of activity: Activity, named name: String, model: TrainingModel, now: Date) async throws -> Course? {
        var routes: [ActivityRoute] = []
        if let own = try await model.route(activityID: activity.id) {
            routes = [own]
        } else {
            for part in try await model.components(ofJoinedActivity: activity.id) {
                if let route = try await model.route(activityID: part.id) { routes.append(route) }
            }
        }
        return course(named: name, routes: routes, elevation: activity.elevationSamples, now: now)
    }
}
