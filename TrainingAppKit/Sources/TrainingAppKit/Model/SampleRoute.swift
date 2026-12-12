#if DEBUG
import Foundation
import TrainingCore

/// A made-up route for the simulator (IOS-149): the sample activity has none, so without this the activity's header, the edit
/// sheet's map and the other picture maps can't be seen there. Two laps of an oval round the Vondelpark in Amsterdam, about
/// 4 km, at about 3 m/s.
///
/// Only the simulator uses it, through ``ActivityRouteSource``'s route closure in `AppTabView`, and only for an activity
/// that has no stored route. It needs the map of Amsterdam on the phone (More ▸ Developer ▸ Maps on This Phone).
enum SampleRoute {
    /// The middle of the oval.
    static let center = (latitude: 52.3585, longitude: 4.8665)
    /// How far the athlete runs in a second, in metres.
    static let metresPerSecond = 3.0
    static let laps = 2
    private static let pointsPerLap = 120

    /// The route the simulator shows for an activity: the stored one when there is one, otherwise the made-up one for an outdoor
    /// activity only, so that a treadmill run or a swim still shows how a route-less activity looks.
    ///
    /// - Parameters:
    ///   - activity: The activity; `nil` if it isn't known.
    ///   - stored: The route that is stored for it, if any.
    static func fallback(for activity: Activity?, stored: ActivityRoute?) -> ActivityRoute? {
        if let stored { return stored }
        guard let activity, ActivityWeatherLine.isShown(sport: activity.sport, venue: activity.venue) else { return nil }
        return vondelpark(activityID: activity.id)
    }

    /// The route of an activity, starting at `start`.
    ///
    /// - Parameters:
    ///   - activityID: The activity it belongs to.
    ///   - start: When the first point was recorded; the others follow every `metresPerSecond`.
    static func vondelpark(activityID: UUID, start: Date = Date(timeIntervalSinceReferenceDate: 786_000_000)) -> ActivityRoute {
        var points: [RoutePoint] = []
        var metres = 0.0
        var previous: (Double, Double)?
        for index in 0...(laps * pointsPerLap) {
            let angle = 2 * Double.pi * Double(index) / Double(pointsPerLap)
            // An oval along the park, a little wavy and tilted 20 degrees, 1.4 km by 0.35 km.
            let along = 0.0070 * cos(angle) * (1 + 0.06 * sin(3 * angle))
            let across = 0.0016 * sin(angle) * (1 + 0.10 * cos(2 * angle))
            let tilt = -20 * Double.pi / 180
            let east = along * cos(tilt) - across * sin(tilt)
            let north = along * sin(tilt) + across * cos(tilt)
            let latitude = center.latitude + north * 0.62
            let longitude = center.longitude + east
            if let previous {
                let dLat = (latitude - previous.0) * 111_320
                let dLon = (longitude - previous.1) * 111_320 * cos(latitude * Double.pi / 180)
                metres += (dLat * dLat + dLon * dLon).squareRoot()
            }
            previous = (latitude, longitude)
            points.append(RoutePoint(
                latitude: latitude, longitude: longitude, altitude: 1.5 + 1.2 * sin(metres / 180),
                timestamp: start.addingTimeInterval(metres / metresPerSecond), horizontalAccuracy: 5))
        }
        return ActivityRoute(activityID: activityID, points: points)
    }
}
#endif
