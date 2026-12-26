import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("DisplayPeriod")
struct DisplayPeriodTests {
    private func day(_ offset: Int) -> Date {
        Date(timeIntervalSince1970: 1_700_000_000 + Double(offset) * 86400)
    }

    private func makeModel(timeZone: String = "UTC", weekStartsOn: Weekday = .monday) -> TrainingModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store
        )
        let athlete = AthleteProfile.fixture(weekStartsOn: weekStartsOn, timeZoneIdentifier: timeZone)
        return TrainingModel(stores: stores, athlete: athlete)
    }

    /// A view model on a plan of five micro-cycles of `length` days, the middle one containing `day(0)`.
    private func uniformViewModel(_ model: TrainingModel, length: Int) async throws -> MicroCycleViewModel {
        let calendar = calendar(model)
        let start = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        try await seedPlan(model, lengths: Array(repeating: length, count: 5), anchoredAt: start, index: 2)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        viewModel.goToToday(asOf: day(0))
        return viewModel
    }

    /// Adds a macro and meso spanning `lengths.count` consecutive micro-cycles of the given lengths,
    /// with the micro at `index` starting on `anchoredAt`.
    private func seedPlan(
        _ model: TrainingModel, lengths: [Int], anchoredAt anchor: Date, index: Int,
        phase: CyclePhase = .build
    ) async throws {
        let calendar = calendar(model)
        var cursor = calendar.date(byAdding: .day, value: -lengths[..<index].reduce(0, +), to: anchor)!
        var micros: [(Date, Date)] = []
        for length in lengths {
            let last = calendar.date(byAdding: .day, value: length - 1, to: cursor)!
            micros.append((cursor, last))
            cursor = calendar.date(byAdding: .day, value: length, to: cursor)!
        }
        let whole = micros.first!.0...micros.last!.1
        let macro = TrainingCycle(level: .macro, phase: .build, name: "Ultra prep", dateRange: whole)
        let meso = TrainingCycle(level: .meso, phase: phase, name: "Build 1", dateRange: whole, parentID: macro.id)
        let cycles = micros.enumerated().map { offset, range in
            TrainingCycle(
                level: .micro, phase: phase, name: "Micro \(offset + 1)",
                dateRange: range.0...range.1, parentID: meso.id
            )
        }
        try await model.add([macro, meso] + cycles)
    }

    private func calendar(_ model: TrainingModel) -> Calendar {
        MicroCycleViewModel.calendar(for: model.athlete)
    }

    private func dayCount(_ range: ClosedRange<Date>, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: range.lowerBound, to: range.upperBound).day! + 1
    }

    @Test("a calendar week is 7 days starting on the athlete's week-start day")
    func calendarWeekFactory() {
        let calendar = calendar(makeModel())
        let week = DisplayPeriod.calendarWeek(containing: day(3), calendar: calendar)

        #expect(week.lengthInDays == 7)
        #expect(calendar.component(.weekday, from: week.start) == Weekday.monday.rawValue)
    }

    @Test("a length below 1 is raised to 1")
    func lengthIsClamped() {
        #expect(DisplayPeriod(start: day(0), lengthInDays: 0).lengthInDays == 1)
    }

    @Test("days, last day, neighbors, chart, load and highlight ranges scale with the length", arguments: [7, 10, 14])
    func periodGeometry(length: Int) {
        let calendar = calendar(makeModel())
        let period = DisplayPeriod(start: calendar.startOfDay(for: day(0)), lengthInDays: length)

        #expect(period.days(calendar: calendar).count == length)
        #expect(period.days(calendar: calendar).first == period.start)
        #expect(period.days(calendar: calendar).last == period.lastDay(calendar: calendar))
        #expect(period.next(calendar: calendar).start == calendar.date(byAdding: .day, value: length, to: period.start))
        #expect(period.previous(calendar: calendar).next(calendar: calendar) == period)

        let chart = period.chartRange(calendar: calendar)
        #expect(dayCount(chart, calendar) == 3 * length)
        #expect(chart.lowerBound == period.previous(calendar: calendar).start)
        #expect(chart.upperBound == period.next(calendar: calendar).lastDay(calendar: calendar))

        let load = period.loadRange(calendar: calendar)
        #expect(dayCount(load, calendar) == 5 * length)
        #expect(period.highlightRange(calendar: calendar).upperBound == period.next(calendar: calendar).start)
    }

    @Test("the view model's ranges, days and navigation follow the displayed length", arguments: [7, 10, 14])
    func viewModelFollowsLength(length: Int) async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let viewModel = try await uniformViewModel(model, length: length)
        let start = viewModel.displayedPeriodStart

        #expect(viewModel.periodDates.count == length)
        #expect(viewModel.periodDates(offsetPeriods: 1).first == calendar.date(byAdding: .day, value: length, to: start))
        #expect(viewModel.periodDates(offsetPeriods: -1).first == calendar.date(byAdding: .day, value: -length, to: start))
        #expect(dayCount(viewModel.chartRange, calendar) == 3 * length)
        #expect(viewModel.chartRange.lowerBound == calendar.date(byAdding: .day, value: -length, to: start))
        #expect(viewModel.displayedPeriodRange.upperBound == calendar.date(byAdding: .day, value: length, to: start))

        viewModel.goToNextPeriod()
        #expect(viewModel.displayedPeriodStart == calendar.date(byAdding: .day, value: length, to: start))
        viewModel.goToPreviousPeriod()
        viewModel.goToPreviousPeriod()
        #expect(viewModel.displayedPeriodStart == calendar.date(byAdding: .day, value: -length, to: start))
    }

    @Test("the displayed period defaults to a calendar week")
    func defaultsToCalendarWeek() {
        let model = makeModel()
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        #expect(viewModel.displayedPeriod.lengthInDays == 7)
        #expect(viewModel.displayedPeriod.start == viewModel.displayedPeriodStart)
    }

    @Test("the date range description ends on the period's last day", arguments: [7, 10, 14])
    func descriptionEndsOnLastDay(length: Int) async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let viewModel = try await uniformViewModel(model, length: length)
        let last = viewModel.displayedPeriod.lastDay(calendar: calendar)
        let expected = last.formatted(
            Date.FormatStyle(calendar: calendar, timeZone: viewModel.athleteTimeZone).day().month(.abbreviated).year()
        )

        #expect(viewModel.displayedPeriodDateRangeDescription.hasSuffix(expected))
    }

    @Test("the cache window is the displayed period and one neighbor either side", arguments: [7, 10, 14])
    func cacheWindowFollowsLength(length: Int) async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let viewModel = try await uniformViewModel(model, length: length)

        let period = viewModel.displayedPeriod
        #expect(viewModel.cachedPeriods == [period.previous(calendar: calendar), period, period.next(calendar: calendar)])
        #expect(viewModel.periodNoun == (length == 7 ? "Week" : "Micro-Cycle"))
    }

    @Test("caches for the same start date but another length are separate entries")
    func cachesAreKeyedByLength() {
        let start = day(0)
        #expect(DisplayPeriod(start: start, lengthInDays: 7) != DisplayPeriod(start: start, lengthInDays: 10))
    }

    @Test("the form card totals build for a period of any length", arguments: [7, 10, 14])
    func statsCompareWithPreviousPeriod(length: Int) async throws {
        let model = makeModel()
        let viewModel = try await uniformViewModel(model, length: length)
        // No data: the totals still build for any length.
        let totals = viewModel.formCardTotals(for: viewModel.displayedPeriodStart, asOf: day(0))
        #expect(totals.all.map(\.done) == [0, 0, 0])
    }

    // MARK: Planned micro-cycles (MVP5-107)

    private func start(of micro: Int, lengths: [Int], first: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: lengths[..<micro].reduce(0, +), to: first)!
    }

    @Test("a date inside a 10- or 14-day micro shows that micro, a date outside shows the calendar week", arguments: [10, 14])
    func microContainingDate(length: Int) async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let first = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        let lengths = [length, 7, length]
        try await seedPlan(model, lengths: lengths, anchoredAt: first, index: 0)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        viewModel.goToPeriod(containing: calendar.date(byAdding: .day, value: length - 1, to: first)!)
        #expect(viewModel.displayedPeriod == DisplayPeriod(start: first, lengthInDays: length))
        #expect(viewModel.periodDates.count == length)

        let outside = calendar.date(byAdding: .day, value: 3 * length + 20, to: first)!
        viewModel.goToPeriod(containing: outside)
        #expect(viewModel.displayedPeriod == DisplayPeriod.calendarWeek(containing: outside, calendar: calendar))
    }

    @Test("paging crosses micro, 7-day micro and calendar-week boundaries in both directions")
    func pagingAcrossBoundaries() async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let first = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        let lengths = [10, 14, 7]
        try await seedPlan(model, lengths: lengths, anchoredAt: first, index: 0)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        viewModel.goToPeriod(containing: first)

        var starts: [Date] = [viewModel.displayedPeriodStart]
        var seen: [Int] = [viewModel.displayedLengthInDays]
        for _ in 0..<4 {
            viewModel.goToNextPeriod()
            starts.append(viewModel.displayedPeriodStart)
            seen.append(viewModel.displayedLengthInDays)
        }
        // 10 → 14 → 7 (planned), then the rest of that calendar week (4 days) and whole weeks.
        #expect(seen == [10, 14, 7, 4, 7])
        #expect(starts[1] == calendar.date(byAdding: .day, value: 10, to: first))
        #expect(starts[2] == calendar.date(byAdding: .day, value: 24, to: first))
        #expect(starts[3] == calendar.date(byAdding: .day, value: 31, to: first))

        for expected in starts.dropLast().reversed() {
            viewModel.goToPreviousPeriod()
            #expect(viewModel.displayedPeriodStart == expected)
        }
        #expect(viewModel.displayedLengthInDays == 10)
    }

    @Test("neighbors come from the plan, so the chart and load windows follow their lengths")
    func neighborsDifferInLength() async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let first = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        let lengths = [7, 10, 14, 7, 10]
        try await seedPlan(model, lengths: lengths, anchoredAt: first, index: 0)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        viewModel.goToPeriod(containing: calendar.date(byAdding: .day, value: 7, to: first)!) // the 10-day micro

        #expect(dayCount(viewModel.chartRange, calendar) == 7 + 10 + 14)
        #expect(dayCount(viewModel.chartRange(for: viewModel.displayedPeriodStart), calendar) == 31)
        let load = viewModel.chartRange.lowerBound
        #expect(load == first)
        #expect(viewModel.cachedPeriods.map(\.lengthInDays) == [7, 10, 14])
        #expect(viewModel.periodDates(offsetPeriods: 1).count == 14)
        #expect(viewModel.periodDates(offsetPeriods: -1).count == 7)
    }

    @Test("a calendar week next to a micro is cut short so periods never overlap")
    func calendarWeekIsClippedAtMicro() async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let monday = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        // A 10-day micro starting on the Thursday after `monday`.
        let microStart = calendar.date(byAdding: .day, value: 10, to: monday)!
        try await seedPlan(model, lengths: [10], anchoredAt: microStart, index: 0)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        viewModel.goToPeriod(containing: calendar.date(byAdding: .day, value: 8, to: monday)!)
        let before = viewModel.displayedPeriod
        #expect(before.lastDay(calendar: calendar) == calendar.date(byAdding: .day, value: -1, to: microStart))
        viewModel.goToNextPeriod()
        #expect(viewModel.displayedPeriodStart == microStart)
        viewModel.goToNextPeriod()
        // The week after the micro starts the day after it, not on a Monday.
        #expect(viewModel.displayedPeriodStart == calendar.date(byAdding: .day, value: 10, to: microStart))
    }

    @Test("the header context names macro, meso, micro, phase and the week in the plan")
    func cycleContextHeader() async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let first = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        try await seedPlan(model, lengths: [7, 10, 14], anchoredAt: first, index: 0, phase: "ultra-specific")
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        viewModel.goToPeriod(containing: calendar.date(byAdding: .day, value: 12, to: first)!)
        await viewModel.refreshMicroOrder()
        let context = try #require(viewModel.cycleContext())
        #expect(context.planLine == "Ultra-Specific phase › Build 1 · Build")
        #expect(context.microIndexInPlan == 2)
        #expect(context.lengthInDays == 10)
        #expect(context.phase == "ultra-specific")
        #expect(context.phaseTitle == "Ultra-Specific")
        #expect(context.loadRole == .build)
        #expect(viewModel.displayedTitle == "Micro 2")

        viewModel.goToPeriod(containing: calendar.date(byAdding: .day, value: 300, to: first)!)
        #expect(viewModel.cycleContext() == nil)
        #expect(viewModel.displayedTitle == "Week \(viewModel.displayedWeekOfYear)")
    }

    @Test("a planned micro of 7 days is titled by its calendar week")
    func sevenDayMicroTitle() async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let first = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        try await seedPlan(model, lengths: [7, 7], anchoredAt: first, index: 0)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        viewModel.goToPeriod(containing: first)
        await viewModel.refreshMicroOrder()

        #expect(viewModel.cycleContext()?.microIndexInPlan == 1)
        #expect(viewModel.displayedTitle == "Week \(viewModel.displayedWeekOfYear)")
    }

    @Test("the plan line leaves out the macro, also in the meso's name, missing levels and a role that repeats the phase")
    func planLine() {
        func context(macro: String?, meso: String?, phase: CyclePhase, role: MicroLoadRole?) -> CycleContext {
            CycleContext(
                macroName: macro, mesoName: meso, phase: phase, loadRole: role,
                microIndexInPlan: 1, lengthInDays: 7
            )
        }
        func line(macro: String?, meso: String?, phase: CyclePhase, role: MicroLoadRole?) -> String {
            context(macro: macro, meso: meso, phase: phase, role: role).planLine
        }

        #expect(line(macro: "Spring", meso: "Meso 2", phase: .build, role: .recovery) == "Build phase › Meso 2 · Recovery")
        #expect(line(macro: "Triphasic", meso: "Triphasic Meso 1", phase: "conditioning", role: .build) == "Conditioning phase › Meso 1 · Build")
        #expect(line(macro: "Tri", meso: "Triphasic Meso 1", phase: .build, role: nil) == "Build phase › Triphasic Meso 1")
        #expect(line(macro: "Spring", meso: "Spring ", phase: .build, role: nil) == "Build phase › Spring ")
        #expect(line(macro: nil, meso: nil, phase: .build, role: nil) == "Build phase")
        #expect(line(macro: "Spring", meso: nil, phase: "recovery", role: .recovery) == "Recovery phase")
        #expect(
            context(macro: "Spring", meso: "Spring Meso 2", phase: .build, role: .recovery).spokenPlanLine
                == "Build phase, Meso 2, Recovery"
        )
    }

    @Test("a plan that loads after the jump switches the calendar week to its micro")
    func loadRefreshesDisplayedPeriod() async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let first = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        #expect(viewModel.displayedLengthInDays == 7)

        try await seedPlan(model, lengths: [14], anchoredAt: first, index: 0)
        await viewModel.load(asOf: day(0))

        #expect(viewModel.displayedPeriod == DisplayPeriod(start: first, lengthInDays: 14))
    }

    @Test("a 10-day micro across the autumn DST change keeps 10 calendar days and pages cleanly")
    func dstBoundary() async throws {
        let model = makeModel(timeZone: "Europe/Amsterdam")
        let calendar = calendar(model)
        // Clocks go back on 2026-10-25, a 25-hour day inside the micro.
        let micro = calendar.date(from: DateComponents(year: 2026, month: 10, day: 22))!
        try await seedPlan(model, lengths: [7, 10, 14], anchoredAt: micro, index: 1)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: micro)
        viewModel.goToPeriod(containing: calendar.date(from: DateComponents(year: 2026, month: 10, day: 26))!)

        let period = viewModel.displayedPeriod
        #expect(period == DisplayPeriod(start: micro, lengthInDays: 10))
        let days = viewModel.periodDates
        #expect(days.count == 10)
        #expect(days.allSatisfy { calendar.startOfDay(for: $0) == $0 })
        #expect(calendar.component(.day, from: days[3]) == 25)
        #expect(calendar.dateComponents([.hour], from: days[3], to: days[4]).hour == 25)
        #expect(calendar.component(.day, from: period.lastDay(calendar: calendar)) == 31)

        viewModel.goToNextPeriod()
        #expect(viewModel.displayedPeriodStart == calendar.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        #expect(viewModel.displayedLengthInDays == 14)
        viewModel.goToPreviousPeriod()
        #expect(viewModel.displayedPeriod == period)
    }

    @Test("a micro starting mid-week still replaces the picked calendar week once the plan loads")
    func midWeekMicroAfterLateLoad() async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let monday = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        let wednesday = calendar.date(byAdding: .day, value: 2, to: monday)!
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        // Written to the store only, so `model.cycles` doesn't know it yet.
        let macro = TrainingCycle(level: .macro, phase: .build, name: "Plan", dateRange: wednesday...calendar.date(byAdding: .day, value: 9, to: wednesday)!)
        let meso = TrainingCycle(level: .meso, phase: .build, name: "Block", dateRange: macro.dateRange, parentID: macro.id)
        let micro = TrainingCycle(level: .micro, phase: .build, name: "Micro", dateRange: macro.dateRange, parentID: meso.id)
        try await model.stores.cycleStore.upsert([macro, meso, micro])

        viewModel.goToPeriod(containing: calendar.date(byAdding: .day, value: 3, to: monday)!)
        #expect(viewModel.displayedLengthInDays == 7)
        await viewModel.load(asOf: day(0))

        #expect(viewModel.displayedPeriod == DisplayPeriod(start: wednesday, lengthInDays: 10))
    }

    @Test("the cycle notes of a period are its micro, meso and macro, and are saved (KIT-38)")
    func cycleNotes() async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let first = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        try await seedPlan(model, lengths: [7, 7], anchoredAt: first, index: 0)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        viewModel.goToPeriod(containing: first)

        var entries = viewModel.cycleNoteEntries(for: first)
        #expect(entries.map(\.level) == [.micro, .meso, .macro])
        #expect(entries.map(\.notes) == ["", "", ""])

        #expect(viewModel.cycleNotesSummary(for: first) == (nil, false))

        entries[1].notes = " Hills "
        #expect(await viewModel.saveCycleNotes([entries[1]]))
        #expect(viewModel.cycleNoteEntries(for: first).map(\.notes) == ["", "Hills", ""])
        #expect(viewModel.cycleNotesSummary(for: first) == (nil, true))
    }

    @Test("a period outside the plan has no cycle notes (KIT-38)")
    func noCycleNotes() {
        let viewModel = MicroCycleViewModel(model: makeModel(), refresher: FakeRefresher(), today: day(0))
        #expect(viewModel.cycleNoteEntries(for: day(0)).isEmpty)
    }

    @Test("the position in the plan follows changes to the plan")
    func microOrderFollowsPlanChanges() async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let first = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        try await seedPlan(model, lengths: [10, 10, 10], anchoredAt: first, index: 2)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        viewModel.goToPeriod(containing: first)
        await viewModel.refreshMicroOrder()
        #expect(viewModel.displayedTitle == "Micro 3")

        let firstMicro = try #require(model.cycles.filter { $0.level == .micro }.min { $0.dateRange.lowerBound < $1.dateRange.lowerBound })
        try await model.stores.cycleStore.deleteCycle(id: firstMicro.id)
        await viewModel.refreshPeriodCachesIfNeeded(asOf: day(0))

        #expect(viewModel.displayedTitle == "Micro 2")
    }

    @Test("with Sunday as the week start, calendar weeks run Sunday to Saturday and meet a micro cleanly")
    func sundayWeekStart() async throws {
        let model = makeModel(weekStartsOn: .sunday)
        let calendar = calendar(model)
        let sunday = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        #expect(calendar.component(.weekday, from: sunday) == Weekday.sunday.rawValue)
        let microStart = calendar.date(byAdding: .day, value: 11, to: sunday)!
        try await seedPlan(model, lengths: [10], anchoredAt: microStart, index: 0)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))

        viewModel.goToPeriod(containing: calendar.date(byAdding: .day, value: 8, to: sunday)!)
        #expect(viewModel.displayedPeriodStart == calendar.date(byAdding: .day, value: 7, to: sunday))
        #expect(viewModel.displayedLengthInDays == 4)
        viewModel.goToNextPeriod()
        #expect(viewModel.displayedPeriodStart == microStart)
    }

    @Test("a gap between two micros is covered by calendar weeks, each date in exactly one period")
    func gapBetweenMicros() async throws {
        let model = makeModel()
        let calendar = calendar(model)
        let first = MicroCycleViewModel.weekStart(containing: day(0), calendar: calendar)
        let laterStart = calendar.date(byAdding: .day, value: 24, to: first)!
        try await seedPlan(model, lengths: [10], anchoredAt: first, index: 0)
        try await seedSecondPlan(model, lengths: [7], anchoredAt: laterStart)
        let viewModel = MicroCycleViewModel(model: model, refresher: FakeRefresher(), today: day(0))
        viewModel.goToPeriod(containing: first)
        await viewModel.load(asOf: day(0))

        var covered = 0
        var cursor = first
        while cursor < calendar.date(byAdding: .day, value: 31, to: first)! {
            #expect(viewModel.displayedPeriodStart == cursor)
            covered += viewModel.displayedLengthInDays
            cursor = calendar.date(byAdding: .day, value: viewModel.displayedLengthInDays, to: cursor)!
            viewModel.goToNextPeriod()
        }
        #expect(covered == 31)
    }

    /// A second macro with one micro-cycle, so a plan can have a gap.
    private func seedSecondPlan(_ model: TrainingModel, lengths: [Int], anchoredAt anchor: Date) async throws {
        let calendar = calendar(model)
        let last = calendar.date(byAdding: .day, value: lengths[0] - 1, to: anchor)!
        let macro = TrainingCycle(level: .macro, phase: .build, name: "Later", dateRange: anchor...last)
        let meso = TrainingCycle(level: .meso, phase: .build, name: "Later block", dateRange: anchor...last, parentID: macro.id)
        let micro = TrainingCycle(level: .micro, phase: .build, name: "Later micro", dateRange: anchor...last, parentID: meso.id)
        try await model.add([macro, meso, micro])
    }
}
