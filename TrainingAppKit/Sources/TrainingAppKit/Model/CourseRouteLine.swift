import Foundation
import GeoCore
import Tracks
import TrainingCore

/// A ``Course`` as GeoMapKit's route (IOS-157), so ``RouteMapView`` and ``RouteSketchView`` draw it like a workout's route.
enum CourseRouteLine {
    /// The course's line, one stretch, over the points with a valid coordinate; `nil` with fewer than two.
    static func make(_ course: Course) -> Route? {
        let points = course.points.filter(\.hasValidCoordinate).map {
            TrackPoint(latitude: $0.latitude, longitude: $0.longitude, elevation: $0.altitude)
        }
        guard points.count >= 2 else { return nil }
        return try? Route(name: course.name, points: points)
    }

    /// The place `distance` metres along a course of `courseLength` metres, on its map line `route`; `nil` outside
    /// the course. The map's route measures its length a little differently from ``Course/distanceMeters``, so the
    /// distance is taken as a share of the course, and the marker lands where the chart says.
    static func coordinate(atDistance distance: Double, ofCourseLength courseLength: Double, on route: Route) -> Coordinate? {
        guard courseLength > 0, (0...courseLength).contains(distance) else { return nil }
        return route.coordinate(atDistance: distance / courseLength * route.length)
    }
}
