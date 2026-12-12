import Foundation
import Tracks
import TrainingCore

/// Reads a ``Course`` from a GPX file (IOS-157), for the Courses list on the iPhone and the Mac.
///
/// The line is the file's first track with at least two places, its segments joined in order (a course is run in one
/// go, so a break in the recording is not a break in the course); without one, the first route (`<rte>`) with at least
/// two places. Points that aren't on the globe are left out, and so is a point at the same place as the one before.
/// The name is the track's or route's, else the file's own (`<metadata><name>`), else the file name without its
/// extension; an empty one is named by `TrainingModel.save(_:asOf:)`.
enum CourseGPXReader {
    enum ReadError: Error, Equatable, LocalizedError {
        /// The file has no track and no route with two places.
        case noLine
        /// The file isn't GPX, or can't be read.
        case unreadable(String)

        var errorDescription: String? {
            switch self {
            case .noLine: "That GPX file has no route or track to use as a course."
            case .unreadable(let reason): "That file can't be read as GPX (\(reason))."
            }
        }
    }

    /// The course in GPX `data`.
    ///
    /// - Parameters:
    ///   - data: The file's contents.
    ///   - fileName: The file's name, with or without its extension, for a file whose line has no name.
    ///   - now: When it is read, its ``Course/modifiedAt``.
    /// - Throws: ``ReadError``.
    static func course(from data: Data, fileName: String? = nil, now: Date = .now) throws -> Course {
        let file: GPXFile
        do { file = try GPXFile(data: data) } catch { throw ReadError.unreadable("\(error)") }
        let lines = file.tracks.map { (name: $0.name, points: points(of: $0.points)) }
            + file.routes.map { (name: $0.name, points: points(of: $0.points)) }
        guard let line = lines.first(where: { $0.points.count >= 2 }) else { throw ReadError.noLine }
        let name = [line.name, file.name, fileName.map { ($0 as NSString).deletingPathExtension }]
            .lazy.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
        return Course(name: name, points: line.points, source: .gpx, modifiedAt: now)
    }

    /// Reads the course of a GPX file the athlete picked or dropped.
    ///
    /// A file from the file picker lives outside the app, so it is read with the security-scoped access the picker
    /// gives, and the access ends when the file has been read.
    ///
    /// - Throws: ``ReadError``.
    static func course(contentsOf url: URL, now: Date = .now) throws -> Course {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw ReadError.unreadable(error.localizedDescription) }
        return try course(from: data, fileName: url.lastPathComponent, now: now)
    }

    /// The course points of a GPX line: on the globe, a height only where it is a number, and no point twice in a row.
    private static func points(of trackPoints: [TrackPoint]) -> [CoursePoint] {
        var points: [CoursePoint] = []
        for trackPoint in trackPoints {
            let point = CoursePoint(
                latitude: trackPoint.coordinate.latitude, longitude: trackPoint.coordinate.longitude,
                altitude: trackPoint.elevation.flatMap { $0.isFinite ? $0 : nil })
            guard point.hasValidCoordinate else { continue }
            if let last = points.last, last.latitude == point.latitude, last.longitude == point.longitude { continue }
            points.append(point)
        }
        return points
    }
}
