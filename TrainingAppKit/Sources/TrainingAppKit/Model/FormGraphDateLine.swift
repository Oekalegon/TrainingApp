import Foundation

/// A dashed vertical line of the form graph, where a week begins.
struct FormGraphDateLine: Equatable, Sendable, Identifiable {
    /// The week's first day, whose date is written below the line.
    let day: Date
    /// Where the line stands on the x-axis.
    let date: Date

    var id: Date { day }
}
