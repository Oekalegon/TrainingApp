import Foundation
import TrainingCore

/// A cycle's fields in the Mac inspector (MAC-106).
struct CycleDraft: Equatable {
    var name: String
    var phase: CyclePhase
    /// Only a micro-cycle has one.
    var loadRole: MicroLoadRole?
    /// How many days the cycle covers; only a micro-cycle's can be changed.
    var lengthInDays: Int
    /// Why the cycle is shaped as it is (KIT-38), as typed; empty without notes.
    var notes: String

    init(_ cycle: TrainingCycle, calendar: Calendar) {
        name = cycle.name
        phase = cycle.phase
        loadRole = cycle.loadRole
        lengthInDays = CycleSchedule.lengthInDays(of: cycle, calendar: calendar)
        notes = cycle.notes ?? ""
    }
}

/// How the cycles of one training plan change when one of them is edited (MAC-106).
enum CycleSchedule {
    static func lengthInDays(of cycle: TrainingCycle, calendar: Calendar) -> Int {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: cycle.dateRange.lowerBound),
            to: calendar.startOfDay(for: cycle.dateRange.upperBound)
        ).day ?? 0
        return days + 1
    }

    /// The micro-cycle that starts the day after `micro` ends: the one a change of length takes days from, or
    /// gives them to.
    static func next(after micro: TrainingCycle, in cycles: [TrainingCycle], calendar: Calendar) -> TrainingCycle? {
        guard micro.level == .micro,
              let day = calendar.date(
                byAdding: .day, value: 1, to: calendar.startOfDay(for: micro.dateRange.upperBound)
              )
        else { return nil }
        return cycles.first {
            $0.level == .micro && $0.planID == micro.planID && $0.id != micro.id
                && calendar.isDate($0.dateRange.lowerBound, inSameDayAs: day)
        }
    }

    /// The lengths a micro-cycle can have: the boundary with the next one moves, and each keeps a day. `nil`
    /// when nothing starts the day after it, since the end of the plan stays where it is.
    static func lengthRange(of micro: TrainingCycle, in cycles: [TrainingCycle], calendar: Calendar) -> ClosedRange<Int>? {
        guard let next = next(after: micro, in: cycles, calendar: calendar) else { return nil }
        return 1...(lengthInDays(of: micro, calendar: calendar) + lengthInDays(of: next, calendar: calendar) - 1)
    }

    /// The cycles that change when `micro` gets `length` days: the micro, the next one, and the meso- and
    /// macro-cycles around either whose own boundary lies between them. Empty when the length can't be had.
    static func resized(
        _ micro: TrainingCycle, to length: Int, in cycles: [TrainingCycle], calendar: Calendar
    ) -> [TrainingCycle] {
        let delta = length - lengthInDays(of: micro, calendar: calendar)
        guard delta != 0, let next = next(after: micro, in: cycles, calendar: calendar),
              lengthRange(of: micro, in: cycles, calendar: calendar)?.contains(length) == true,
              let end = calendar.date(byAdding: .day, value: delta, to: micro.dateRange.upperBound),
              let start = calendar.date(byAdding: .day, value: delta, to: next.dateRange.lowerBound)
        else { return [] }
        var first = micro
        first.dateRange = micro.dateRange.lowerBound...end
        var second = next
        second.dateRange = start...next.dateRange.upperBound
        var changed = [first, second]

        let byID = Dictionary(cycles.map { ($0.id, $0) }, uniquingKeysWith: { one, _ in one })
        func ancestors(of cycle: TrainingCycle) -> [TrainingCycle] {
            var found: [TrainingCycle] = []
            var parent = cycle.parentID.flatMap { byID[$0] }
            while let current = parent, !found.contains(where: { $0.id == current.id }) {
                found.append(current)
                parent = current.parentID.flatMap { byID[$0] }
            }
            return found
        }
        let before = ancestors(of: micro)
        let after = ancestors(of: next)
        // One around both keeps its dates.
        let shared = Set(before.map(\.id)).intersection(after.map(\.id))
        for var parent in before where !shared.contains(parent.id) {
            let ended = calendar.isDate(parent.dateRange.upperBound, inSameDayAs: micro.dateRange.upperBound)
            guard ended || end > parent.dateRange.upperBound else { continue }
            parent.dateRange = parent.dateRange.lowerBound...max(end, parent.dateRange.lowerBound)
            changed.append(parent)
        }
        for var parent in after where !shared.contains(parent.id) {
            let began = calendar.isDate(parent.dateRange.lowerBound, inSameDayAs: next.dateRange.lowerBound)
            guard began || start < parent.dateRange.lowerBound else { continue }
            parent.dateRange = min(start, parent.dateRange.upperBound)...parent.dateRange.upperBound
            changed.append(parent)
        }
        return changed
    }

    /// The micro-cycles that go with a meso-cycle's new phase: those that had its old one. A recovery micro
    /// stored with a phase of its own keeps it.
    static func following(_ cycle: TrainingCycle, to phase: CyclePhase, in cycles: [TrainingCycle]) -> [TrainingCycle] {
        guard cycle.level == .meso, phase != cycle.phase else { return [] }
        return cycles.filter { $0.parentID == cycle.id && $0.phase == cycle.phase }.map {
            var micro = $0
            micro.phase = phase
            return micro
        }
    }

    /// The cycle's name without the name of the macro-cycle it begins with: "Week 11" of
    /// "Spring Marathon Week 11".
    static func shortName(of cycle: TrainingCycle, in cycles: [TrainingCycle]) -> String {
        let byID = Dictionary(cycles.map { ($0.id, $0) }, uniquingKeysWith: { one, _ in one })
        var parent = cycle.parentID.flatMap { byID[$0] }
        var seen: Set<UUID> = []
        while let current = parent, seen.insert(current.id).inserted {
            if current.level == .macro, cycle.name.hasPrefix(current.name + " ") {
                return String(cycle.name.dropFirst(current.name.count + 1))
            }
            parent = current.parentID.flatMap { byID[$0] }
        }
        return cycle.name
    }

    /// ``shortName(of:in:)`` as shown: a numbered micro-cycle is a "Week" when it has 7 days, and a
    /// "Micro" otherwise, whatever it was named.
    static func displayName(of cycle: TrainingCycle, in cycles: [TrainingCycle], calendar: Calendar) -> String {
        unitNamed(shortName(of: cycle, in: cycles), for: cycle, calendar: calendar)
    }

    /// `name` with a "Week 3" or "Micro 3" at its end worded by the micro-cycle's length.
    static func unitNamed(_ name: String, for cycle: TrainingCycle, calendar: Calendar) -> String {
        var words = name.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard cycle.level == .micro, words.count >= 2, Int(words[words.count - 1]) != nil,
              ["Week", "Micro"].contains(words[words.count - 2])
        else { return name }
        words[words.count - 2] = lengthInDays(of: cycle, calendar: calendar) == 7 ? "Week" : "Micro"
        return words.joined(separator: " ")
    }

    /// The phases offered in the inspector: the built-in ones, those of the triphasic approach, and any
    /// other the plan already uses.
    static func phases(in cycles: [TrainingCycle]) -> [CyclePhase] {
        var phases: [CyclePhase] = [
            .conditioning, .base, .structural, .specific, .build, .peak, .taper, .race, .recovery, .transition
        ]
        for cycle in cycles where !phases.contains(cycle.phase) {
            phases.append(cycle.phase)
        }
        return phases
    }
}

extension CyclePhase {
    /// The phase as shown to the athlete: "Base".
    var title: String { id.capitalized }
}

extension TrainingCycle {
    /// The load as named after the phase, "Recovery" or "Taper": `nil` for build, which is what a micro-cycle
    /// usually is, and when the phase already says it (a legacy recovery micro has both). The calendar's band and
    /// the plan preview's list read this, so they agree.
    var loadLabel: String? {
        guard let loadRole, loadRole != .build, loadRole.rawValue != phase.id else { return nil }
        return loadRole.rawValue.capitalized
    }

    /// A micro-cycle for recovery, by its load or, as older plans have it, by its phase.
    var isRecoveryMicro: Bool { level == .micro && (loadRole == .recovery || phase == .recovery) }
}
