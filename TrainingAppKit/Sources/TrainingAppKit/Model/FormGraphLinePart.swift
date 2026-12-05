import Foundation
import TrainingCore

/// A stretch of the form graph's fitness line drawn in one colour (IOS-103): in one zone, past and future alike.
struct FormGraphLinePart: Equatable, Sendable, Identifiable {
    /// A point of the line: on a day, or between two days where the zone changes.
    struct Point: Equatable, Sendable {
        let date: Date
        let fitness: Double
    }

    /// The part's place along the line.
    let id: Int
    let zone: TSBZone
    /// At least two, in date order. A part ends on the point the next one starts on, unless days are missing
    /// between them.
    let points: [Point]
}
