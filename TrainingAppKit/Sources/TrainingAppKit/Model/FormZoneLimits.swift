import Foundation
import TrainingCore

/// The form (TSB) values where one `TSBZone` turns into the next (IOS-102), for placing the zone bands of the
/// form graph.
///
/// `TrainingCore` classifies a form value but keeps its limits to itself, so they are searched for with
/// `TSBZone(tsb:guardrails:)`: the app repeats none of them, and a limit changed there or in `PlanGuardrails`
/// moves the bands along with the zones.
struct FormZoneLimits: Equatable, Sendable {
    /// The limits with the default guardrails, which every athlete in the app has: searched for once.
    static let standard = FormZoneLimits()

    /// Where the zones' limits come from.
    let guardrails: PlanGuardrails
    /// The lowest form of each zone but the first, which has none.
    private let lowest: [TSBZone: Double]

    init(guardrails: PlanGuardrails = PlanGuardrails()) {
        self.guardrails = guardrails
        lowest = Dictionary(uniqueKeysWithValues: TSBZone.allCases.dropFirst().map { zone in
            (zone, Self.lowestForm(from: zone, guardrails: guardrails))
        })
    }

    /// The zone a form value is in.
    func zone(form: Double) -> TSBZone {
        TSBZone(tsb: form, guardrails: guardrails)
    }

    /// The lowest form in `zone`, which belongs to it; `nil` for the lowest zone, which has no end below.
    func lowerLimit(of zone: TSBZone) -> Double? {
        lowest[zone]
    }

    /// The form where the zone above `zone` begins, so just outside `zone`; `nil` for the highest zone, which
    /// has no end above.
    func upperLimit(of zone: TSBZone) -> Double? {
        let next = Self.rank(zone) + 1
        guard next < TSBZone.allCases.count else { return nil }
        return lowest[TSBZone.allCases[next]]
    }

    /// A zone's place from most fatigued to most rested: `TSBZone`'s cases are declared in that order.
    private static func rank(_ zone: TSBZone) -> Int {
        TSBZone.allCases.firstIndex(of: zone) ?? 0
    }

    /// The lowest form that is in `zone` or above it, found by halving: a higher form is never in a lower zone.
    /// It narrows down to two neighbouring numbers, so the limit comes out exactly.
    private static func lowestForm(from zone: TSBZone, guardrails: PlanGuardrails) -> Double {
        // Far beyond any form an athlete can have.
        var below = -1_000_000.0
        var within = 1_000_000.0
        while true {
            let middle = below + (within - below) / 2
            guard middle > below, middle < within else { return within }
            if rank(TSBZone(tsb: middle, guardrails: guardrails)) >= rank(zone) {
                within = middle
            } else {
                below = middle
            }
        }
    }
}
