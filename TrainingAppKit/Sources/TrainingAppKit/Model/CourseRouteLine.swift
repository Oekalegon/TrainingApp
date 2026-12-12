import Foundation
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
}
