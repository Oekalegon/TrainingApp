import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("WorkoutFigures")
struct WorkoutFiguresTests {
    @Test("climb stands next to the distance and the load is rightmost")
    func order() {
        let row = WorkoutFigures.Row(duration: "1:40:00", distance: "18 km", climb: "1.2 km", load: "142")
        #expect(WorkoutFigures.columns(row, planned: nil) == [.duration, .distance, .climb, .load])
    }

    @Test("a climb is in whole meters, also when it is more than a kilometer")
    func ascent() {
        let locale = Locale(identifier: "en_US")
        #expect(WorkoutCardStyle.ascentText(meters: 1240.4, locale: locale) == "1,240 m")
        #expect(WorkoutCardStyle.ascentText(meters: 86, locale: locale) == "86 m")
    }

    @Test("a column without a value in either row takes no room")
    func emptyColumns() {
        let row = WorkoutFigures.Row(duration: "0:10:45", load: "42")
        #expect(WorkoutFigures.columns(row, planned: nil) == [.duration, .load])
        #expect(WorkoutFigures.columns(.init(), planned: nil).isEmpty)
    }

    @Test("a column only the plan has a value in is kept, so planned values have somewhere to go")
    func plannedOnlyColumn() {
        let row = WorkoutFigures.Row(duration: "0:45:00")
        let planned = WorkoutFigures.Row(duration: "0:40:00", distance: "8 km", load: "50")
        #expect(WorkoutFigures.columns(row, planned: planned) == [.duration, .distance, .load])
    }

    private func activity(gain: Double) -> Activity {
        Activity(
            source: .manual, sport: .running, start: Date(timeIntervalSince1970: 1_700_000_000), duration: 3000,
            distanceMeters: 9000, elevation: ElevationStats(gainMeters: gain, lossMeters: 0, minMeters: 0, maxMeters: gain)
        )
    }

    private func expectation(load: Double?) -> MicroCycleViewModel.LinkedPlanExpectation {
        .init(
            load: load, duration: 3600, distanceMeters: nil,
            isLoadEstimated: true, isDurationEstimated: false, isDistanceEstimated: false
        )
    }

    @Test("only a climb of more than 50 m is shown")
    func significantClimb() {
        #expect(WorkoutFigures.Row.completed(activity(gain: 50), load: 40, planned: nil).climb == nil)
        #expect(WorkoutFigures.Row.completed(activity(gain: 51), load: 40, planned: nil).climb != nil)
    }

    @Test("a load that rounds to nothing is left out, with a dash where the plan expected one")
    func completedLoad() {
        let flat = activity(gain: 0)
        #expect(WorkoutFigures.Row.completed(flat, load: 42, planned: nil).load == "42")
        #expect(WorkoutFigures.Row.completed(flat, load: 0.3, planned: nil).load == nil)
        #expect(WorkoutFigures.Row.completed(flat, load: nil, planned: expectation(load: 60)).load == "–")
        #expect(WorkoutFigures.Row.completed(flat, load: nil, planned: expectation(load: 0.2)).load == nil)
        #expect(WorkoutFigures.Row.expected(expectation(load: 60)).load == "60")
    }

    @Test("a missed workout shows no load")
    func missedLoad() {
        let workout = StructuredWorkout(
            name: "Run", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1200), target: .heartRateZone(2))])]
        )
        let summary = MicroCycleViewModel.PlannedCardSummary.make(
            plan: PlannedActivity(workoutID: workout.id, date: Date(timeIntervalSince1970: 1_700_000_000), expectedLoadOverride: 70),
            workout: workout, athlete: .fixture(), calculator: StatisticsCalculator(estimator: TRIMPPlanEstimator())
        )
        #expect(WorkoutFigures.Row.upcoming(summary, isMissed: false).load == "70")
        #expect(WorkoutFigures.Row.upcoming(summary, isMissed: true).load == nil)
        #expect(WorkoutFigures.Row.upcoming(summary, isMissed: true).duration != nil)
    }

    @Test("columns that don't fit beside each other wrap onto further rows")
    func wrapping() {
        let columns: [WorkoutFigures.Column] = [.duration, .distance, .climb, .load]
        #expect(WorkoutFigures.groups(columns, columnsPerRow: nil) == [columns])
        #expect(WorkoutFigures.groups(columns, columnsPerRow: 2) == [[.duration, .distance], [.climb, .load]])
        #expect(WorkoutFigures.groups([.duration, .distance, .load], columnsPerRow: 2) == [[.duration, .distance], [.load]])
        #expect(WorkoutFigures.groups([], columnsPerRow: 2).isEmpty)
    }

    @Test("what starts under the badge moves down by as far as it reaches below the name; nothing at large text")
    func overhang() {
        #expect(WorkoutCardStyle.badgeOverhang(capHeight: 12, descent: 4) == 10)
        #expect(WorkoutCardStyle.badgeOverhang(capHeight: 28, descent: 9) == 0)
    }

    @Test("a narrow card of the calendar leaves out the climb first, then the distance, then the load")
    func dropping() {
        let columns: [WorkoutFigures.Column] = [.duration, .distance, .climb, .load]
        #expect(WorkoutFigures.columns(columns, dropping: 0) == columns)
        #expect(WorkoutFigures.columns(columns, dropping: 1) == [.duration, .distance, .load])
        #expect(WorkoutFigures.columns(columns, dropping: 2) == [.duration, .load])
        #expect(WorkoutFigures.columns(columns, dropping: 3) == [.duration])
        // Something always stays.
        #expect(WorkoutFigures.columns([.load], dropping: 3) == [.load])
    }
}
