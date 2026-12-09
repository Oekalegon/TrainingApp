import Foundation
import Tracks
import TrainingCore

/// The line the activity screen draws on the map (MVP4-109): a recorded ``ActivityRoute`` as GeoMapKit's route.
enum ActivityRouteLine {
    /// - Parameter recordings: The activity's route, or for a joined activity the routes of its parts in order. Each
    ///   is a stretch of its own, so no line is drawn across the break between two parts.
    /// - Returns: The line, or `nil` when there are fewer than two places to draw (an indoor workout, no GPS).
    static func make(_ recordings: [ActivityRoute]) -> Route? {
        var points: [TrackPoint] = []
        var starts: [Int] = []
        for recording in recordings {
            let valid = recording.points.filter(\.hasValidCoordinate)
            guard !valid.isEmpty else { continue }
            starts.append(points.count)
            points += valid.map {
                TrackPoint(latitude: $0.latitude, longitude: $0.longitude, elevation: $0.altitude, time: $0.timestamp)
            }
        }
        guard points.count >= 2 else { return nil }
        return try? Route(points: points, segmentStarts: starts)
    }

    /// The activity's line: its own route, else the routes of the parts it was joined from.
    ///
    /// A route that can't be read counts as none: the sheet then has no map.
    static func load(
        of activityID: UUID, parts: [UUID], from route: (UUID) async throws -> ActivityRoute?
    ) async -> Route? {
        if let own = try? await route(activityID), let line = make([own]) { return line }
        var recordings: [ActivityRoute] = []
        for part in parts {
            if let recording = try? await route(part) { recordings.append(recording) }
        }
        return make(recordings)
    }
}
