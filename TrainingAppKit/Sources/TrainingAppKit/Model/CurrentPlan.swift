import Foundation
import TrainingCore

/// The plan the Dashboard's first card shows (IOS-110, see `docs/design/ios-redesign.md`): the macro-cycle that holds
/// today, with where today's micro-cycle sits in it, or else the next one to start, with its first micro-cycle.
struct CurrentPlan: Equatable, Sendable {
    /// The training plan's name, or the macro-cycle's when it belongs to no stored plan.
    var name: String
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

    /// "12 Weeks", for a plan that hasn't started.
    var lengthText: String { "\(count) \(noun)\(count == 1 ? "" : "s")" }

    /// When a plan starting on `start` begins, as seen on `today`: "Starts tomorrow", then in days up to two weeks, in
    /// weeks up to ten, and in months after that. `start` lies after `today`.
    static func startText(from today: Date, to start: Date, calendar: Calendar) -> String {
        let (first, begin) = (calendar.startOfDay(for: today), calendar.startOfDay(for: start))
        let days = calendar.dateComponents([.day], from: first, to: begin).day ?? 0
        switch days {
        case ...1: return "Starts tomorrow"
        case ..<14: return "Starts in \(days) days"
        case ..<70: return "Starts in \(days / 7) weeks"
        default: return "Starts in \(calendar.dateComponents([.month], from: first, to: begin).month ?? 0) months"
        }
    }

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
    /// The read succeeded and no plan holds today or lies ahead.
    case none
    case plan(CurrentPlan)
    /// No plan holds today, but this one starts later; `startText` says when, see ``CurrentPlan/startText(from:to:calendar:)``.
    case upcoming(CurrentPlan, startText: String)
    /// The read failed and there is no earlier plan to keep showing.
    case failed
}

extension MicroCycleViewModel {
    /// How far ahead, in days, ``upcomingPlan(asOf:)`` looks for a plan's start.
    private static let planLookahead = 3 * 366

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
        return try await plan(of: macro, asOf: today)
    }

    /// The next active plan to start after today, as it will be on its first day; `nil` when there is none. A plan that
    /// is already running doesn't count, even on a day none of its micro-cycles holds.
    ///
    /// - Throws: What the store throws.
    func upcomingPlan(asOf today: Date = .now) async throws -> (plan: CurrentPlan, start: Date)? {
        let day = calendar.startOfDay(for: today)
        let last = calendar.date(byAdding: .day, value: Self.planLookahead, to: day) ?? day
        let cycles = try await model.stores.activeCycles(in: day...last)
        let byID = Dictionary(cycles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let next = cycles
            .filter { $0.level == .micro }
            .sorted { $0.dateRange.lowerBound < $1.dateRange.lowerBound }
            .lazy
            .compactMap { micro in CycleContext.macro(of: micro, in: byID).map { (micro: micro, macro: $0) } }
            .first { calendar.startOfDay(for: $0.macro.dateRange.lowerBound) > day }
        guard let next else { return nil }
        let start = next.micro.dateRange.lowerBound
        return try await plan(of: next.macro, asOf: start).map { ($0, start) }
    }

    /// `macro` as the card shows it on `date`, under its training plan's name.
    private func plan(of macro: TrainingCycle, asOf date: Date) async throws -> CurrentPlan? {
        let all = try await model.stores.activeCycles(in: macro.dateRange)
        guard var plan = CurrentPlan.make(from: all, asOf: date, calendar: calendar) else { return nil }
        if let id = macro.planID, let stored = try await model.stores.trainingPlanStore?.trainingPlans(),
           let name = stored.first(where: { $0.id == id })?.name {
            plan.name = name
        }
        return plan
    }

    /// What the plan card shows after a read. A failed read keeps the plan `previous` showed, if it showed one, since
    /// the plan hasn't changed because the store hiccuped; otherwise it is ``CurrentPlanState/failed``.
    func currentPlanState(after previous: CurrentPlanState, asOf today: Date = .now) async -> CurrentPlanState {
        do {
            if let plan = try await currentPlan(asOf: today) { return .plan(plan) }
            guard let next = try await upcomingPlan(asOf: today) else { return .none }
            return .upcoming(next.plan, startText: CurrentPlan.startText(from: today, to: next.start, calendar: calendar))
        } catch {
            switch previous {
            case .plan, .upcoming: return previous
            case .loading, .none, .failed: return .failed
            }
        }
    }
}
