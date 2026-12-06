import Foundation
import TrainingCore

/// The plan the Dashboard's first card shows (IOS-110, see `docs/design/ios-redesign.md`): the macro-cycle that holds
/// today, with where today's micro-cycle sits in it.
struct CurrentPlan: Equatable, Sendable {
    /// The macro-cycle's name.
    let name: String
    /// Today's micro-cycle: its phase and meso-cycle, for ``CycleContext/planLine``.
    let context: CycleContext
    /// "Week" while every micro-cycle of the plan is 7 days long, otherwise "Micro-Cycle", as the week screen names them
    /// (``MicroCycleViewModel/periodNoun``).
    let noun: String
    /// Today's micro-cycle's place among the plan's, from 1.
    let position: Int
    /// How many micro-cycles the plan has.
    let count: Int
    /// How much of the plan's days have gone by, today included, from 0 to 1.
    let progress: Double

    /// "Week 3 of 12".
    var positionText: String { "\(noun) \(position) of \(count)" }

    /// The plan holding `today`, from `cycles`: every cycle of the plan, at least those overlapping it. `nil` when no
    /// micro-cycle holds today or it hangs under no macro-cycle.
    static func make(from cycles: [TrainingCycle], asOf today: Date, calendar: Calendar) -> CurrentPlan? {
        let day = calendar.startOfDay(for: today)
        func first(_ cycle: TrainingCycle) -> Date { calendar.startOfDay(for: cycle.dateRange.lowerBound) }
        func last(_ cycle: TrainingCycle) -> Date { calendar.startOfDay(for: cycle.dateRange.upperBound) }
        func days(_ cycle: TrainingCycle) -> Int { (calendar.dateComponents([.day], from: first(cycle), to: last(cycle)).day ?? 0) + 1 }

        let byID = Dictionary(cycles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        guard let micro = cycles.first(where: { $0.level == .micro && first($0) <= day && day <= last($0) }),
              let macro = CycleContext.macro(of: micro, in: byID)
        else { return nil }
        let micros = cycles
            .filter { candidate in
                guard candidate.level == .micro, let parent = candidate.parentID.flatMap({ byID[$0] }) else { return false }
                return parent.id == macro.id || parent.parentID == macro.id
            }
            .sorted { $0.dateRange.lowerBound < $1.dateRange.lowerBound }
        guard let position = micros.firstIndex(where: { $0.id == micro.id }) else { return nil }
        let elapsed = (calendar.dateComponents([.day], from: first(macro), to: day).day ?? 0) + 1
        return CurrentPlan(
            name: macro.name,
            context: .make(micro: micro, byID: byID, microIndexInPlan: position + 1, lengthInDays: days(micro)),
            noun: micros.allSatisfy { days($0) == DisplayPeriod.calendarWeekLength } ? "Week" : "Micro-Cycle",
            position: position + 1, count: micros.count,
            progress: min(1, max(0, Double(elapsed) / Double(days(macro))))
        )
    }
}

/// What the Dashboard's plan card shows: the plan, or why there is none to show.
enum CurrentPlanState: Equatable, Sendable {
    /// Nothing has been read yet.
    case loading
    /// The read succeeded and no plan holds today.
    case none
    case plan(CurrentPlan)
    /// The read failed and there is no earlier plan to keep showing.
    case failed
}

extension MicroCycleViewModel {
    /// The plan that holds today, read from the cycle store rather than the model, which holds only the cycles around
    /// the week shown; `nil` when none does.
    ///
    /// - Throws: What the store throws, so that a failed read isn't taken for "no plan".
    func currentPlan(asOf today: Date = .now) async throws -> CurrentPlan? {
        let day = calendar.startOfDay(for: today)
        let near = try await model.stores.activeCycles(in: day...day)
        let byID = Dictionary(near.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        guard let micro = near.first(where: { $0.level == .micro }),
              let macro = CycleContext.macro(of: micro, in: byID)
        else { return nil }
        let all = try await model.stores.activeCycles(in: macro.dateRange)
        return CurrentPlan.make(from: all, asOf: today, calendar: calendar)
    }

    /// What the plan card shows after a read. A failed read keeps the plan `previous` showed, if it showed one, since
    /// the plan hasn't changed because the store hiccuped; otherwise it is ``CurrentPlanState/failed``.
    func currentPlanState(after previous: CurrentPlanState, asOf today: Date = .now) async -> CurrentPlanState {
        do {
            return try await currentPlan(asOf: today).map(CurrentPlanState.plan) ?? .none
        } catch {
            if case .plan = previous { return previous }
            return .failed
        }
    }
}
