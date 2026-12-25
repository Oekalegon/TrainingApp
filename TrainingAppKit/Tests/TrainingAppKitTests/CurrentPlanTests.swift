import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("CurrentPlan (IOS-110)")
struct CurrentPlanTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }()

    private func day(_ offset: Int) -> Date {
        let first = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1))!
        return calendar.date(byAdding: .day, value: offset, to: first)!
    }

    /// A macro named "Ultra prep" under which micros of `lengths` days follow each other from day 0, all under one meso.
    private func plan(lengths: [Int], macroName: String = "Ultra prep") -> [TrainingCycle] {
        var start = 0
        var micros: [(Int, Int)] = []
        for length in lengths {
            micros.append((start, start + length - 1))
            start += length
        }
        let whole = day(0)...day(start - 1)
        let macro = TrainingCycle(level: .macro, phase: .build, name: macroName, dateRange: whole)
        let meso = TrainingCycle(level: .meso, phase: .build, name: "Build 1", dateRange: whole, parentID: macro.id)
        let cycles = micros.enumerated().map { offset, range in
            TrainingCycle(
                level: .micro, phase: .build, name: "Micro \(offset + 1)",
                dateRange: day(range.0)...day(range.1), parentID: meso.id
            )
        }
        return [macro, meso] + cycles
    }

    @Test("today's week of the plan, the phase and meso-cycle, and how far the plan has come")
    func weekOfPlan() throws {
        let current = try #require(CurrentPlan.make(from: plan(lengths: [7, 7, 7, 7]), asOf: day(9), calendar: calendar))

        #expect(current.name == "Ultra prep")
        #expect(current.positionText == "Week 2 of 4")
        #expect(current.context.planLine == "Build phase › Build 1")
        #expect(current.progress == 10.0 / 28.0)
    }

    @Test("the first and the last day of the plan")
    func edges() throws {
        let cycles = plan(lengths: [7, 7])

        #expect(CurrentPlan.make(from: cycles, asOf: day(0), calendar: calendar)?.positionText == "Week 1 of 2")
        #expect(CurrentPlan.make(from: cycles, asOf: day(13), calendar: calendar)?.progress == 1)
    }

    @Test("a plan with micro-cycles of other lengths counts micro-cycles")
    func microCycles() throws {
        let current = try #require(CurrentPlan.make(from: plan(lengths: [7, 10, 14]), asOf: day(12), calendar: calendar))

        #expect(current.positionText == "Micro-Cycle 2 of 3")
    }

    @Test("no plan before it starts, after it ends, or without cycles")
    func noPlan() {
        let cycles = plan(lengths: [7, 7])

        #expect(CurrentPlan.make(from: cycles, asOf: day(-1), calendar: calendar) == nil)
        #expect(CurrentPlan.make(from: cycles, asOf: day(14), calendar: calendar) == nil)
        #expect(CurrentPlan.make(from: [], asOf: day(0), calendar: calendar) == nil)
    }

    @Test("a micro-cycle under no macro-cycle is no plan")
    func noMacro() {
        let micro = TrainingCycle(level: .micro, phase: .build, name: "Micro", dateRange: day(0)...day(6))

        #expect(CurrentPlan.make(from: [micro], asOf: day(2), calendar: calendar) == nil)
    }
}

/// The view-model side of the plan card (IOS-110): the store reads and what a failed one leaves showing.
@MainActor
@Suite("CurrentPlan from the store (IOS-110)")
struct CurrentPlanStoreTests {
    private struct FailingCycleStore: CycleStore {
        struct Failure: Error {}
        func cycles(in range: ClosedRange<Date>) async throws -> [TrainingCycle] { throw Failure() }
        func cycle(id: UUID) async throws -> TrainingCycle? { throw Failure() }
        func upsert(_ cycles: [TrainingCycle]) async throws { throw Failure() }
        func deleteCycle(id: UUID) async throws { throw Failure() }
    }

    private let today = Date(timeIntervalSince1970: 1_700_000_000)

    private func viewModel(failing: Bool = false, cycles: [TrainingCycle] = []) async throws -> MicroCycleViewModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: failing ? FailingCycleStore() : store, raceStore: store, athleteStore: store
        )
        let model = TrainingModel(stores: stores, athlete: AthleteProfile.fixture())
        if !cycles.isEmpty { try await model.add(cycles) }
        return MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: today)
    }

    private func day(_ offset: Int) -> Date {
        Calendar(identifier: .gregorian).date(byAdding: .day, value: offset, to: today)!
    }

    /// A macro of two weeks around today with its micros directly under it, without a meso-cycle.
    private var macroWithoutMeso: [TrainingCycle] {
        let macro = TrainingCycle(level: .macro, phase: .build, name: "Direct", dateRange: day(-3)...day(10))
        let micros = [(-3, 3), (4, 10)].enumerated().map { offset, range in
            TrainingCycle(
                level: .micro, phase: .build, name: "Micro \(offset + 1)",
                dateRange: day(range.0)...day(range.1), parentID: macro.id
            )
        }
        return [macro] + micros
    }

    @Test("the plan holding today is read from the store, also when micro-cycles hang directly under the macro")
    func readsPlan() async throws {
        let viewModel = try await viewModel(cycles: macroWithoutMeso)

        let plan = try #require(try await viewModel.currentPlan(asOf: today))
        #expect(plan.name == "Direct")
        #expect(plan.positionText == "Week 1 of 2")
        #expect(await viewModel.currentPlanState(after: .loading, asOf: today) == .plan(plan))
    }

    @Test("before a plan starts, it is shown with when it does")
    func upcoming() async throws {
        let viewModel = try await viewModel(cycles: macroWithoutMeso)

        let state = await viewModel.currentPlanState(after: .loading, asOf: day(-5))
        guard case .upcoming(let plan, let startText) = state else {
            Issue.record("expected an upcoming plan, got \(state)")
            return
        }
        #expect(plan.name == "Direct")
        #expect(plan.lengthText == "2 Weeks")
        #expect(startText == "Starts in 2 days")
    }

    /// A macro with one micro-cycle per `ranges` entry, in days from today.
    private func plan(_ name: String, planID: UUID? = nil, from: Int, to: Int, micros ranges: [(Int, Int)]) -> [TrainingCycle] {
        let macro = TrainingCycle(level: .macro, phase: .build, name: name, dateRange: day(from)...day(to), planID: planID)
        return [macro] + ranges.map {
            TrainingCycle(
                level: .micro, phase: .build, name: "Micro", dateRange: day($0.0)...day($0.1),
                parentID: macro.id, planID: planID
            )
        }
    }

    @Test("of two plans ahead, the one starting first is shown")
    func earliestUpcoming() async throws {
        let viewModel = try await viewModel(
            cycles: plan("Later", from: 20, to: 26, micros: [(20, 26)]) + plan("Sooner", from: 4, to: 10, micros: [(4, 10)])
        )

        #expect(try await viewModel.upcomingPlan(asOf: today)?.plan.name == "Sooner")
    }

    @Test("a running plan is not announced as starting, on a day none of its micro-cycles holds")
    func gapInRunningPlan() async throws {
        let viewModel = try await viewModel(cycles: plan("Gap", from: -7, to: 13, micros: [(-7, -1), (7, 13)]))

        #expect(await viewModel.currentPlanState(after: .loading, asOf: today) == .none)
    }

    @Test("the card takes the training plan's name; a draft plan is not announced")
    func planNameAndDraft() async throws {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store,
            athleteStore: store, trainingPlanStore: store
        )
        let model = TrainingModel(stores: stores, athlete: AthleteProfile.fixture())
        let active = TrainingPlan(name: "Marathon", status: .active)
        let draft = TrainingPlan(name: "Idea", status: .draft)
        try await store.upsertTrainingPlan(active)
        try await store.upsertTrainingPlan(draft)
        try await model.add(
            plan("Draft", planID: active.id, from: 4, to: 10, micros: [(4, 10)])
                + plan("Sooner draft", planID: draft.id, from: 2, to: 8, micros: [(2, 8)])
        )
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: today)

        #expect(try await viewModel.upcomingPlan(asOf: today)?.plan.name == "Marathon")
    }

    @Test("a plan that has ended is not shown")
    func ended() async throws {
        let viewModel = try await viewModel(cycles: macroWithoutMeso)

        #expect(await viewModel.currentPlanState(after: .loading, asOf: day(30)) == .none)
    }

    @Test("the start is told in days, then weeks, then months", arguments: [
        (1, "Starts tomorrow"), (13, "Starts in 13 days"), (14, "Starts in 2 weeks"),
        (69, "Starts in 9 weeks"), (100, "Starts in 3 months"),
    ])
    func startText(days: Int, text: String) {
        #expect(CurrentPlan.startText(from: day(0), to: day(days), calendar: Calendar(identifier: .gregorian)) == text)
    }

    @Test("no plan is `none`, not a failure")
    func none() async throws {
        let viewModel = try await viewModel()

        #expect(await viewModel.currentPlanState(after: .loading, asOf: today) == .none)
    }

    @Test("a failed read is `failed`, but keeps a plan already shown")
    func failure() async throws {
        let viewModel = try await viewModel(failing: true)
        let shown = CurrentPlanState.plan(CurrentPlan(
            name: "Kept", context: CycleContext(
                macroName: nil, mesoName: nil, phase: .build, loadRole: nil, microIndexInPlan: 1, lengthInDays: 7
            ), noun: "Week", position: 1, count: 1, progress: 0.5
        ))

        #expect(await viewModel.currentPlanState(after: .loading, asOf: today) == .failed)
        #expect(await viewModel.currentPlanState(after: .none, asOf: today) == .failed)
        #expect(await viewModel.currentPlanState(after: shown, asOf: today) == shown)
        let ahead = CurrentPlanState.upcoming(
            CurrentPlan(
                name: "Ahead", context: CycleContext(
                    macroName: nil, mesoName: nil, phase: .build, loadRole: nil, microIndexInPlan: 1, lengthInDays: 7
                ), noun: "Week", position: 1, count: 1, progress: 0
            ), startText: "Starts tomorrow"
        )
        #expect(await viewModel.currentPlanState(after: ahead, asOf: today) == ahead)
    }

    @Test("a card for the Dashboard has no totals, however loaded the days are")
    func cardWithoutTotals() async throws {
        let viewModel = try await viewModel()
        let start = viewModel.period(containing: today).start

        #expect(viewModel.formCard(for: start, asOf: today, includesTotals: false).totals == .none)
    }
}
