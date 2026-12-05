import Foundation
import TrainingCore

/// Where one zone's band of the form graph lies on one day (IOS-103).
struct FormGraphBandPoint: Equatable, Sendable, Identifiable {
    /// The area the point belongs to: one zone, over one unbroken stretch of the past or of what is to come.
    let series: String
    let zone: TSBZone
    let day: Date
    /// On the fitness axis, see ``FormGraph/band(for:on:in:)``.
    let range: ClosedRange<Double>
    /// Whether the area is the one after today, which is fainter.
    let isFuture: Bool

    var id: String { "\(series) \(day.timeIntervalSinceReferenceDate)" }
}
