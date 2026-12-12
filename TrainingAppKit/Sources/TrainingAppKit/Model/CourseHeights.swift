import Foundation
import GeoCore
import TrainingCore

/// Heights for the points of a course that have none (IOS-163): a course drawn on the map, a GPX file without
/// `<ele>`, the drawn stretches of a changed course. They come from the height grids of the map blocks the points lie
/// in (``HeightLookup``), on the Mac and on the iPhone alike.
///
/// A course is filled in only when every point without a height can have one: half a profile would make a climb
/// that is wrong. Points that have a height keep it.
enum CourseHeights {
    /// The course with its missing heights filled in; `nil` when none is missing, or one can't be found yet.
    static func filled(_ course: Course, height: @Sendable (Coordinate) async -> Double?) async -> Course? {
        guard course.points.contains(where: { $0.hasValidCoordinate && $0.altitude == nil }) else { return nil }
        var filled = course
        for index in filled.points.indices where filled.points[index].hasValidCoordinate && filled.points[index].altitude == nil {
            let point = filled.points[index]
            guard let found = await height(Coordinate(latitude: point.latitude, longitude: point.longitude)) else { return nil }
            filled.points[index].altitude = found
        }
        return filled
    }

    /// `course` with the heights that can be filled in now, or as it is: for a course about to be saved.
    static func completed(_ course: Course, lookup: HeightLookup?) async -> Course {
        guard let lookup else { return course }
        return await filled(course, height: { await lookup.height(at: $0) }) ?? course
    }

    /// Fills in every course of `model` that lacks heights and can have them, and saves it: the course's change goes to
    /// the other device like any other.
    ///
    /// - Returns: The number of courses filled in.
    @MainActor
    @discardableResult
    static func fillAll(in model: TrainingModel, lookup: HeightLookup, asOf now: Date = .now) async -> Int {
        var count = 0
        for summary in model.courses {
            guard let course = try? await model.course(id: summary.id),
                  let filled = await filled(course, height: { await lookup.height(at: $0) }) else { continue }
            // Changed meanwhile (renamed, drawn again): the next run fills it in.
            guard model.courses.first(where: { $0.id == summary.id })?.modifiedAt == summary.modifiedAt else { continue }
            if (try? await model.save(filled, asOf: now)) != nil { count += 1 }
        }
        return count
    }
}
