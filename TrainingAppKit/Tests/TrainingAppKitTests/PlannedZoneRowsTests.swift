import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Planned workout's expected time in zones (IOS-168)")
struct PlannedZoneRowsTests {
    private let athlete = AthleteProfile.fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)

    private func step(_ kind: StepKind, minutes: Double, _ target: IntensityTarget?) -> WorkoutStep {
        WorkoutStep(kind: kind, goal: .time(minutes * 60), target: target)
    }

    private func rows(_ blocks: [WorkoutBlock]) -> PlannedZoneRows? {
        let workout = StructuredWorkout(name: "Run", sport: .running, blocks: blocks)
        return PlannedZoneRows(
            steps: IntensityProfile.timedSteps(workout, athlete: athlete),
            isForecast: PlannedIntensityClassifier().plannedTimeInZones(workout, athlete: athlete).isForecast)
    }

    @Test("every zone has a row, in order, with its time and share, passing through the zones between steps; no 'No Target' row when every step has one")
    func everyZone() throws {
        let zones = try #require(rows([
            WorkoutBlock(steps: [step(.warmup, minutes: 10, .heartRateZone(1))]),
            WorkoutBlock(steps: [step(.work, minutes: 4, .heartRateZone(4)), step(.recovery, minutes: 3, .heartRateZone(1))], repetitions: 5),
            WorkoutBlock(steps: [step(.cooldown, minutes: 5, .heartRateZone(2))]),
        ]))
        #expect(zones.rows.map(\.zone) == HeartRateZone.allCases)
        // Each work step rises from zone 1 through 2 and 3 (10 + 20 + 20 s), each recovery falls from 4 through 3 and 2
        // (20 + 40 + 40 s), and the cool-down rises from 1 to 2 (10 s).
        #expect(zones.rows.map(\.seconds) == [1060, 590, 300, 1050, 0])
        #expect(zones.rows.map(\.seconds).reduce(0, +) == 3000)
        #expect(abs(zones.rows.map(\.fraction).reduce(0, +) - 1) < 1e-9)
        #expect(zones.largestFraction == 1060.0 / 3000)
        #expect(!zones.isForecast)
        #expect(zones.rows[3].title == "Zone 4")
    }

    @Test("steps without a target come last as 'No Target', and count in the shares")
    func noTargetLast() throws {
        let zones = try #require(rows([
            WorkoutBlock(steps: [step(.warmup, minutes: 15, nil), step(.work, minutes: 15, .heartRateZone(3))]),
        ]))
        let last = try #require(zones.rows.last)
        #expect(last.zone == nil)
        #expect(last.title == "No Target")
        #expect(last.seconds == 900)
        #expect(last.fraction == 0.5)
        #expect(zones.rows.count == 6)
    }

    @Test("left out when no step has a target")
    func withoutTargets() {
        #expect(rows([WorkoutBlock(steps: [step(.work, minutes: 30, nil)])]) == nil)
    }

    @Test("a distance step makes the times a forecast")
    func forecast() throws {
        let zones = try #require(rows([
            WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .distance(5000), target: .heartRateZone(2))]),
        ]))
        #expect(zones.isForecast)
        #expect(zones.rows[1].fraction == 1)
    }

    @Test("heart rate passes through every zone between two steps, slower down than up")
    func passage() {
        let up = PlannedZoneRows.passage(from: .recovery, to: .threshold, stepSeconds: 600)
        #expect(up.map(\.zone) == [.recovery, .aerobic, .tempo])
        #expect(up.map(\.seconds) == [10, 20, 20])
        let down = PlannedZoneRows.passage(from: .threshold, to: .recovery, stepSeconds: 600)
        #expect(down.map(\.zone) == [.threshold, .tempo, .aerobic])
        #expect(down.map(\.seconds) == [20, 40, 40])
        #expect(PlannedZoneRows.passage(from: .tempo, to: .tempo, stepSeconds: 600).isEmpty)
    }

    @Test("a short step keeps part of its time in its own zone")
    func shortStep() throws {
        let passage = PlannedZoneRows.passage(from: .recovery, to: .anaerobic, stepSeconds: 40)
        let total = passage.reduce(0) { $0 + $1.seconds }
        #expect(abs(total - 40 * PlannedZoneRows.largestPassageShare) < 1e-9)
        let zones = try #require(rows([
            WorkoutBlock(steps: [step(.work, minutes: 10, .heartRateZone(1)), WorkoutStep(kind: .work, goal: .time(40), target: .heartRateZone(5))]),
        ]))
        #expect(abs(zones.rows[4].seconds - 10) < 1e-9)
    }

    @Test("a step without a target breaks the passage: the next one counts in its zone from its start")
    func noTargetBreaks() throws {
        let zones = try #require(rows([
            WorkoutBlock(steps: [step(.work, minutes: 5, .heartRateZone(1)), step(.work, minutes: 5, nil), step(.work, minutes: 5, .heartRateZone(4))]),
        ]))
        #expect(zones.rows.map(\.seconds) == [300, 0, 0, 300, 0, 300])
    }
}
