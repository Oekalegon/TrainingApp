import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Planned workout steps table (IOS-167)")
struct PlannedStepTableTests {
    /// Karvonen zones from 50 to 190 bpm, as in ``IntensityProfileTests``.
    private let athlete = AthleteProfile.fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)

    private func step(_ kind: StepKind, _ seconds: TimeInterval, _ target: IntensityTarget? = nil) -> WorkoutStep {
        WorkoutStep(kind: kind, goal: .time(seconds), target: target)
    }

    /// 10 min warm-up, 2 × (5 min work, 2:30 recovery), 5 min cool-down: 30 min in all.
    private func intervals(sport: Sport = .running) -> StructuredWorkout {
        StructuredWorkout(name: "Intervals", sport: sport, blocks: [
            WorkoutBlock(steps: [step(.warmup, 600, .heartRateZone(1))]),
            WorkoutBlock(steps: [step(.work, 300, .heartRateZone(4)), step(.recovery, 150, .heartRateZone(1))], repetitions: 2),
            WorkoutBlock(steps: [step(.cooldown, 300)]),
        ])
    }

    @Test("the card lists a repeated block's steps once under its count; the detail unfolds the repetitions")
    func compactAndUnfolded() {
        let table = PlannedStepTable(intervals(), athlete: athlete, distanceSystem: .metric)

        #expect(table.compactRows.map(\.title) == ["Warm-up", "Work", "Recovery", "Cool-down"])
        #expect(table.compactRows.allSatisfy { $0.repeatText == nil })
        #expect(table.compactRows.map(\.id) == Array(0..<4))
        #expect(table.groups.map(\.repetitions) == [1, 2, 1])
        #expect(table.groups.map { $0.rows.map(\.title) } == [["Warm-up"], ["Work", "Recovery"], ["Cool-down"]])
        #expect(table.groups.map(\.headerText) == [nil, "Repeats × 2", nil])
        #expect(table.groups[1].spokenHeader == "Repeats 2 times")
        #expect(table.compactRows.map(\.goal) == ["10:00", "5:00", "2:30", "5:00"])
        #expect(table.compactRows.allSatisfy { $0.span == nil })

        #expect(table.rows.map(\.title) == ["Warm-up", "Work", "Recovery", "Work", "Recovery", "Cool-down"])
        #expect(table.rows.map(\.repeatText) == [nil, "1 of 2", "1 of 2", "2 of 2", "2 of 2", nil])
        #expect(table.rows.map(\.id) == Array(0..<6))
        #expect(table.rows[1].target == table.compactRows[1].target)
        #expect(table.rows.last?.target == nil)
    }

    @Test("each unfolded step has its stretch of the profile, in order, from start to end")
    func spansFollowTheProfile() throws {
        let table = PlannedStepTable(intervals(), athlete: athlete, distanceSystem: .metric)
        let spans = try table.rows.map { try #require($0.span) }
        let seconds = spans.map { (($0.upperBound - $0.lowerBound) * 1800).rounded() }
        #expect(seconds == [600, 300, 150, 300, 150, 300])
        #expect(spans.first?.lowerBound == 0)
        #expect(abs(spans.last!.upperBound - 1) < 1e-9)
        for (previous, next) in zip(spans, spans.dropFirst()) {
            #expect(abs(previous.upperBound - next.lowerBound) < 1e-9)
        }
        // The zones the profile draws: a work step is in its target's zone, its repeat too; the compact row takes it.
        // The cool-down without a target is in zone 1, as an easy step is assumed to be.
        #expect(table.rows.map(\.zone) == [.recovery, .threshold, .recovery, .threshold, .recovery, .recovery])
        #expect(table.compactRows[1].zone == .threshold)
        #expect(table.profile != nil)
    }

    @Test("another sport has the rows without a profile, zones or spans")
    func otherSport() {
        let table = PlannedStepTable(intervals(sport: .cycling), athlete: athlete, distanceSystem: .metric)
        #expect(table.profile == nil)
        #expect(table.rows.count == 6)
        #expect(table.rows.allSatisfy { $0.span == nil && $0.zone == nil })
        #expect(table.compactRows.count == 4)
    }

    @Test("a block repeated 0 times isn't listed, and the steps after it keep their place on the profile")
    func zeroRepetitions() throws {
        let workout = StructuredWorkout(name: "Odd", sport: .running, blocks: [
            WorkoutBlock(steps: [step(.work, 300, .heartRateZone(4))], repetitions: 0),
            WorkoutBlock(steps: [step(.warmup, 600, .heartRateZone(1))]),
        ])
        let table = PlannedStepTable(workout, athlete: athlete, distanceSystem: .metric)
        #expect(table.compactRows.map(\.title) == ["Warm-up"])
        #expect(table.rows.map(\.title) == ["Warm-up"])
        let span = try #require(table.rows.first?.span)
        #expect(span.lowerBound == 0 && abs(span.upperBound - 1) < 1e-9)
    }

    @Test("VoiceOver reads a row's step, repeat, goal and target")
    func spokenText() {
        let table = PlannedStepTable(intervals(), athlete: athlete, distanceSystem: .metric)
        let work = table.compactRows[1]
        #expect(PlannedStepTable.spokenText(of: work) == "Work, 5:00, \(work.target ?? "")")
        #expect(PlannedStepTable.spokenText(of: table.rows[3]).hasPrefix("Work, 2 of 2, 5:00"))
        #expect(PlannedStepTable.spokenText(of: table.rows.last!) == "Cool-down, 5:00")
    }
}
