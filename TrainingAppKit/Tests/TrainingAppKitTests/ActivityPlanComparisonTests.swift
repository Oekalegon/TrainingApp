import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

/// The planned workout card's figures and rows (IOS-126).
@MainActor
@Suite("ActivityPlanComparison")
struct ActivityPlanComparisonTests {
    private let base = Date(timeIntervalSince1970: 1_699_920_000)
    private let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
    private func at(_ seconds: Double) -> Date { base.addingTimeInterval(seconds) }

    private let workout = StructuredWorkout(name: "Easy Run", sport: .running, blocks: [
        WorkoutBlock(steps: [WorkoutStep(kind: .warmup, goal: .time(300))]),
        WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(600), target: .heartRateRange(150, 160))]),
        WorkoutBlock(steps: [WorkoutStep(kind: .cooldown, goal: .time(300))])
    ])

    private func recorded(_ ends: [Double]) -> [ActivityStep] {
        var start = 0.0
        return ends.enumerated().map { index, end in
            defer { start = end }
            return ActivityStep(block: index, repetition: 0, step: 0, start: at(start), end: at(end))
        }
    }

    private func comparison(
        steps: [ActivityStep], duration: Double, heartRate: Double = 155, workout override: StructuredWorkout? = nil
    ) -> ActivityPlanComparison? {
        let plan = override ?? workout
        let samples = stride(from: 0.0, through: duration, by: 5).map { HeartRateSample(time: at($0), bpm: heartRate) }
        let activity = Activity(source: .manual, sport: .running, start: base, duration: duration, heartRate: samples, steps: steps)
        let linked = MicroCycleViewModel.linkedSteps(of: activity, workout: plan)
        return ActivityPlanComparison.make(
            activity: activity, workout: plan, athlete: athlete, blocks: linked.blocks, areRecorded: linked.areRecorded,
            afterPlan: linked.after, system: .metric
        )
    }

    @Test("planned and done duration are shown with the signed difference")
    func durationFigure() throws {
        let result = try #require(comparison(steps: recorded([300, 900, 1272]), duration: 1272))
        let duration = try #require(result.figures.first { $0.label == "Duration" })
        #expect(duration.planned == "20:00")
        #expect(!duration.isPlannedEstimated)
        #expect(duration.done == "21:12")
        #expect(duration.difference == "+1:12")
        #expect(duration.relativeDifference == "+6 %")

        let short = try #require(comparison(steps: recorded([300, 900, 1140]), duration: 1140))
        #expect(short.figures[0].difference == "−1:00")
        #expect(short.figures[0].relativeDifference == "−5 %")
        let exact = try #require(comparison(steps: recorded([300, 900, 1200]), duration: 1200))
        #expect(exact.figures[0].difference == "0")
        #expect(exact.figures[0].relativeDifference == "0 %")
    }

    @Test("a distance is planned only when every step has a distance")
    func distanceFigure() throws {
        #expect(try #require(comparison(steps: [], duration: 1200)).figures.map(\.label) == ["Duration"])

        let distances = StructuredWorkout(name: "5 k", sport: .running, blocks: [
            WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .distance(5000))])
        ])
        let activity = Activity(source: .manual, sport: .running, start: base, duration: 1500, distanceMeters: 5400)
        let result = try #require(ActivityPlanComparison.make(
            activity: activity, workout: distances, athlete: athlete, blocks: [], areRecorded: false, afterPlan: nil, system: .metric
        ))
        let distance = try #require(result.figures.first { $0.label == "Distance" })
        #expect(distance.planned == "5 km")
        #expect(distance.done == "5.4 km")
        #expect(distance.difference == "+400 m")
        #expect(distance.relativeDifference == "+8 %")
        // The duration of a distance workout is a forecast.
        #expect(result.figures.first { $0.label == "Duration" }?.isPlannedEstimated == true)
    }

    @Test("a workout of time steps plans an estimated distance from the athlete's paces")
    func estimatedDistance() throws {
        let activity = Activity(source: .manual, sport: .running, start: base, duration: 1200, distanceMeters: 4000)
        let result = try #require(ActivityPlanComparison.make(
            activity: activity, workout: workout, athlete: athlete, blocks: [], areRecorded: false, afterPlan: nil, system: .metric
        ))
        let distance = try #require(result.figures.first { $0.label == "Distance" })
        #expect(distance.isPlannedEstimated)
        #expect(distance.done == "4 km")
        #expect(distance.relativeDifference.hasSuffix(" %"))
        // Without a distance recorded there is nothing to compare.
        let without = Activity(source: .manual, sport: .running, start: base, duration: 1200)
        let none = try #require(ActivityPlanComparison.make(
            activity: without, workout: workout, athlete: athlete, blocks: [], areRecorded: false, afterPlan: nil, system: .metric
        ))
        #expect(none.figures.map(\.label) == ["Duration"])
    }

    @Test("the relative difference rounds to a whole percent with its sign")
    func relativeDifference() {
        #expect(ActivityPlanComparison.relative(30, of: 1000) == "+3 %")
        #expect(ActivityPlanComparison.relative(-125, of: 1000) == "−13 %")
        #expect(ActivityPlanComparison.relative(2, of: 1000) == "0 %")
    }

    @Test("with recorded steps each row carries its figures and score, and the card its two shares")
    func scored() throws {
        let result = try #require(comparison(steps: recorded([300, 900, 1200]), duration: 1200))
        #expect(result.isScored)
        #expect(result.completed == 1)
        #expect(result.steps.map(\.title) == ["Warm-up", "Work", "Cool-down"])
        #expect(result.steps.map(\.id) == [0, 1, 2])
        #expect(result.steps[1].actual?.duration == "10:00")
        #expect(result.steps[1].onTarget == 1)
        #expect(result.steps[0].onTarget == nil)
        // Each row names the recorded step a tap highlights.
        #expect(result.steps.map(\.recordedStepID) == [0, 1, 2])
        #expect(result.onTarget == 1)
    }

    @Test("a skipped step is marked and lowers completed only")
    func skipped() throws {
        let result = try #require(comparison(steps: recorded([300, 900]), duration: 900))
        #expect(result.steps[2].isSkipped)
        #expect(result.steps[2].completed == 0)
        #expect(result.steps[2].recordedStepID == nil)
        #expect(abs((result.completed ?? 0) - 15.0 / 20.0) < 0.001)
        #expect(result.onTarget == 1)
    }

    @Test("a highlighted step lies where it was recorded; a skipped or unknown one has no stretch")
    func stepSpan() throws {
        let result = try #require(comparison(steps: recorded([300, 900]), duration: 900))
        let spans = (0..<2).map { ActivityChartData.StepSpan(id: $0, kind: nil, start: Double($0) * 300, end: Double($0 + 1) * 300) }
        #expect(result.span(ofStep: result.steps[1].id, in: spans) == 300...600)
        #expect(result.span(ofStep: result.steps[2].id, in: spans) == nil)
        #expect(result.span(ofStep: 99, in: spans) == nil)
    }

    @Test("the interval table reads a recorded, a skipped and an unrecorded step aloud")
    func intervalTableSpokenText() throws {
        let result = try #require(comparison(steps: recorded([300, 900]), duration: 900))
        let done = ActivityIntervalsTable.spokenText(of: result.steps[1], measure: nil)
        #expect(done.hasPrefix("Goal \(result.steps[1].goal), time 10:00"))
        let withHeartRate = ActivityPlanComparison.StepRow(
            id: 0, title: "Work", goal: "5:00", target: nil, targetSymbol: nil, repeatText: nil,
            actual: WorkoutStepActual(
                duration: "5:02", distance: nil, averageHeartRate: "152", averagePace: "6:32 /km", wasGoalMet: nil, secondsPerKilometer: 392
            ),
            isSkipped: false, recordedStepID: 0, completed: nil, onTarget: nil
        )
        let running = ActivityPaceMeasure(sport: .running, system: .metric)
        #expect(ActivityIntervalsTable.spokenText(of: withHeartRate, measure: running)
            == "Goal 5:00, time 5:02, pace 6:32 /km, average heart rate 152 beats per minute")
        // A ride reads as a speed, and an imperial runner's pace is per mile.
        let cycling = ActivityPaceMeasure(sport: .cycling, system: .metric)
        #expect(ActivityIntervalsTable.spokenText(of: withHeartRate, measure: cycling).contains("speed 9.2 km/h"))
        let imperial = ActivityPaceMeasure(sport: .running, system: .imperial)
        #expect(ActivityIntervalsTable.spokenText(of: withHeartRate, measure: imperial).contains("pace 10:31 /mi"))
        #expect(ActivityIntervalsTable.spokenText(of: result.steps[2], measure: nil).hasSuffix("skipped"))
        let unscored = try #require(comparison(steps: [], duration: 1200))
        #expect(ActivityIntervalsTable.spokenText(of: unscored.steps[0], measure: nil).hasSuffix("not recorded"))
    }

    @Test("a step bar spans its recorded step, strongest for the fastest; a skipped step has none")
    func stepBars() throws {
        func step(_ id: Int, secondsPerKilometer: Double?) -> ActivityPlanComparison.StepRow {
            ActivityPlanComparison.StepRow(
                id: id, title: "Work", goal: "5:00", target: nil, targetSymbol: nil, repeatText: nil,
                actual: secondsPerKilometer.map {
                    WorkoutStepActual(duration: "5:00", distance: nil, averageHeartRate: nil, averagePace: nil,
                                      wasGoalMet: nil, secondsPerKilometer: $0)
                },
                isSkipped: secondsPerKilometer == nil, recordedStepID: secondsPerKilometer == nil ? nil : id,
                completed: nil, onTarget: nil)
        }
        let spans = (0..<3).map { ActivityChartData.StepSpan(id: $0, kind: nil, start: Double($0) * 300, end: Double($0 + 1) * 300) }
        let measure = try #require(ActivityPaceMeasure(sport: .running, system: .metric))
        let steps = [step(0, secondsPerKilometer: 400), step(1, secondsPerKilometer: 300), step(2, secondsPerKilometer: 350), step(3, secondsPerKilometer: nil)]
        let bars = ActivityBar.make(steps: steps, spans: spans, measure: measure)
        #expect(bars.map(\.id) == [0, 1, 2])
        #expect(bars.map(\.span) == [0...300, 300...600, 600...900])
        #expect(bars.map(\.strength) == [0, 1, 0.5])
        // The pace chart's range is kept while every bar is inside it, and lowered for a slower one.
        #expect(ActivityBarsTimeChart.domain(-360 ... -300, holding: [-359], slowestShown: -390) == -360 ... -300)
        #expect(ActivityBarsTimeChart.domain(-360 ... -300, holding: [-380], slowestShown: -390) == -386 ... -300)

        // A rest stood still neither stretches the range nor takes part in the blue's scale.
        let floor = ActivityBar.slowestShown(-420 ... -240, measure: measure)
        #expect(floor == -510)
        let rested = ActivityBar.make(
            steps: [step(0, secondsPerKilometer: 400), step(1, secondsPerKilometer: 250), step(2, secondsPerKilometer: 18_000)],
            spans: spans, measure: measure, slowestShown: floor)
        #expect(rested.map(\.strength) == [0, 1, 0])
        #expect(ActivityBarsTimeChart.domain(-420 ... -240, holding: [-18_000], slowestShown: floor).lowerBound == -528)
        // Never slower than a stop, however wide the pace chart's range.
        #expect(ActivityBar.slowestShown(-1900 ... -240, measure: measure) == -2000)
    }

    @Test("a split bar spans its split, and a split the track does not reach has none")
    func splitBars() throws {
        let measure = try #require(ActivityPaceMeasure(sport: .running, system: .metric))
        let rows = [
            ActivitySplitRow(split: ActivitySplit(id: 1, meters: 1000, seconds: 360, value: 360, isPartial: false), span: 0...360, averageBPM: nil),
            ActivitySplitRow(split: ActivitySplit(id: 2, meters: 1000, seconds: 300, value: 300, isPartial: false), span: 360...660, averageBPM: nil),
            ActivitySplitRow(split: ActivitySplit(id: 3, meters: 200, seconds: 60, value: 300, isPartial: true), span: nil, averageBPM: nil)
        ]
        let bars = ActivityBar.make(splits: rows, measure: measure)
        #expect(bars.map(\.span) == [0...360, 360...660])
        #expect(bars.map(\.strength) == [0, 1])
    }

    @Test("without recorded steps the plan is shown alone, with no scores")
    func unscored() throws {
        let result = try #require(comparison(steps: [], duration: 1200))
        #expect(!result.isScored)
        #expect(result.completed == nil && result.onTarget == nil)
        #expect(result.steps.count == 3)
        #expect(result.steps.allSatisfy { $0.actual == nil && !$0.isSkipped && $0.completed == nil })
        #expect(result.steps[1].target != nil)
    }

    @Test("a repeating block's rows say which repetition they are, and the time after the plan is kept apart")
    func repeatsAndAfterPlan() throws {
        let intervals = StructuredWorkout(name: "2x", sport: .running, blocks: [
            WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(120), target: .heartRateRange(150, 160))], repetitions: 2)
        ])
        let steps = [
            ActivityStep(block: 0, repetition: 0, step: 0, start: at(0), end: at(120)),
            ActivityStep(block: 0, repetition: 1, step: 0, start: at(120), end: at(240))
        ]
        let result = try #require(comparison(steps: steps, duration: 400, workout: intervals))
        #expect(result.steps.map(\.repeatText) == ["1 of 2", "2 of 2"])
        #expect(result.afterPlan != nil)
        #expect(result.steps.count == 2)
    }

    @Test("without a workout there is no comparison")
    func noWorkout() {
        let activity = Activity(source: .manual, sport: .running, start: base, duration: 600)
        #expect(ActivityPlanComparison.make(
            activity: activity, workout: nil, athlete: athlete, blocks: [], areRecorded: false, afterPlan: nil
        ) == nil)
    }

    @Test("a share is written as a whole percent")
    func percent() {
        // The separator before the sign follows the device's locale.
        let text = ActivityPlanComparison.percentText(0.944)
        #expect(text.hasPrefix("94") && text.hasSuffix("%") && !text.contains("."))
    }

    @Test("a workout with an open step has no planned duration, only the steps")
    func openStep() throws {
        let open = StructuredWorkout(name: "Open", sport: .running, blocks: [
            WorkoutBlock(steps: [WorkoutStep(kind: .warmup, goal: .open)]),
            WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(300))])
        ])
        let result = try #require(comparison(steps: recorded([200, 500]), duration: 500, workout: open))
        #expect(result.figures.isEmpty)
        #expect(result.steps.count == 2)
    }

    @Test("the detail view model builds its comparison from the plan link, once")
    func viewModelWiring() throws {
        let activity = Activity(
            source: .manual, sport: .running, start: base, duration: 1200,
            heartRate: stride(from: 0.0, through: 1200, by: 5).map { HeartRateSample(time: at($0), bpm: 155) },
            steps: recorded([300, 900, 1200]))
        let linked = MicroCycleViewModel.linkedSteps(of: activity, workout: workout)
        let link = PlanLinkContext(
            linkedPlan: nil, linkedPlanSteps: linked.blocks, linkedPlanStepsAreRecorded: linked.areRecorded,
            linkedPlanAfter: linked.after, isAmbiguous: false, candidates: [])
        let viewModel = ActivityDetailViewModel(activity: activity, athlete: athlete, planLinkContext: link, planWorkout: workout)
        let comparison = try #require(viewModel.planComparison)
        #expect(comparison.workoutName == "Easy Run")
        #expect(comparison.isScored)
        #expect(viewModel.planComparison == comparison)
        // Without a workout there is none.
        #expect(ActivityDetailViewModel(activity: activity, athlete: athlete).planComparison == nil)
    }
}
