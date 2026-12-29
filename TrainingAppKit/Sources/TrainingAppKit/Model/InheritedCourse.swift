import Foundation

/// The course a planned workout without one of its own is run on (TRN-56), and where it comes from.
struct InheritedCourse: Equatable, Sendable {
    enum Source: Sendable {
        /// The default of the template the workout is made from.
        case template
        /// A race on the same day.
        case race
    }

    let courseID: UUID
    let source: Source
}
