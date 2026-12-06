import Foundation

/// A micro-cycle's distance, time and load, done against planned, for the form card (IOS-104).
///
/// "Planned" is everything the plan holds for the micro-cycle, also what is done and what was missed, so that a
/// past micro-cycle shows how much of its plan was done.
struct FormCardTotals: Equatable, Sendable {
    /// The main sport's distance, since distances of different sports don't add up to anything.
    let distance: FormCardTotal
    /// The time of every sport.
    let time: FormCardTotal
    /// The load of every sport.
    let load: FormCardTotal

    var all: [FormCardTotal] { [distance, time, load] }

    /// The same totals while the micro-cycle's days aren't loaded, so that they don't read as nothing done and
    /// nothing planned.
    /// Totals of nothing, for a card that doesn't show them.
    static let none = FormCardTotals(
        distance: FormCardTotal(kind: .distance, done: 0, planned: 0),
        time: FormCardTotal(kind: .time, done: 0, planned: 0),
        load: FormCardTotal(kind: .load, done: 0, planned: 0)
    )

    var notLoaded: FormCardTotals {
        func unknown(_ total: FormCardTotal) -> FormCardTotal {
            var total = total
            total.isLoaded = false
            return total
        }
        return FormCardTotals(distance: unknown(distance), time: unknown(time), load: unknown(load))
    }
}
