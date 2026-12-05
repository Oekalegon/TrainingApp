import Foundation
import TrainingCore

/// The circle of one day on the form graph: that day's own fitness and form zone, unaveraged.
struct FormGraphMarker: Equatable, Sendable, Identifiable {
    /// Start of the day.
    let day: Date
    /// Its height: the day's fitness.
    let value: Double
    /// The zone of the day's own form.
    let zone: TSBZone

    var id: Date { day }
}
