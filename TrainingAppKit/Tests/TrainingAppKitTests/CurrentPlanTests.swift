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
