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
        return PlannedZoneRows(PlannedIntensityClassifier().plannedTimeInZones(workout, athlete: athlete))
    }

    @Test("every zone has a row, in order, with its time and share; no 'No Target' row when every step has one")
    func everyZone() throws {
        let zones = try #require(rows([
            WorkoutBlock(steps: [step(.warmup, minutes: 10, .heartRateZone(1))]),
            WorkoutBlock(steps: [step(.work, minutes: 4, .heartRateZone(4)), step(.recovery, minutes: 3, .heartRateZone(1))], repetitions: 5),
            WorkoutBlock(steps: [step(.cooldown, minutes: 5, .heartRateZone(2))]),
        ]))
        #expect(zones.rows.map(\.zone) == HeartRateZone.allCases)
        #expect(zones.rows.map(\.seconds) == [1500, 300, 0, 1200, 0])
        #expect(zones.rows.map(\.fraction) == [0.5, 0.1, 0, 0.4, 0])
        #expect(abs(zones.rows.map(\.fraction).reduce(0, +) - 1) < 1e-9)
        #expect(zones.largestFraction == 0.5)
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
}
