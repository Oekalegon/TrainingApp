import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

/// The planned-workout sheet's sliders (MVP2-106, MVP2-163, MVP5-166): each offers TrainingKit's grid for the template's kind
/// inside its range, plus the range's ends and the default, so the thumb starts where the template says and a value lands on
/// something the athlete would plan.
@Suite("Template parameter sliders (MVP2-163)")
struct TemplateSliderTests {
    private func parameter(_ unit: ParameterUnit, _ range: ClosedRange<Double>, default value: Double? = nil) -> WorkoutTemplateParameter {
        WorkoutTemplateParameter(key: "p", name: "P", unit: unit, defaultValue: value ?? range.lowerBound, range: range)
    }

    @Test("every built-in parameter offers its default and both ends, ascending and without repeats")
    func builtIns() {
        for template in BuiltInWorkoutTemplates.all {
            for parameter in template.parameters {
                let values = parameter.sliderValues(kind: template.kind)
                let range = parameter.sliderRange
                #expect(values.first == range.lowerBound, "\(template.name) / \(parameter.key)")
                #expect(values.last == range.upperBound, "\(template.name) / \(parameter.key)")
                #expect(values.contains(parameter.defaultValue), "\(template.name) / \(parameter.key)")
                #expect(zip(values, values.dropFirst()).allSatisfy { $0 < $1 }, "\(template.name) / \(parameter.key)")
                #expect(values.count >= 2, "\(template.name) / \(parameter.key)")
            }
        }
    }

    @Test("a long run moves by kilometres, never 12.32 km; other kinds keep the grid")
    func longRun() throws {
        let distance = parameter(.meters, 10_000...35_000, default: 20_000)
        #expect(distance.sliderValues(kind: .long).prefix(4) == [10_000, 11_000, 12_000, 13_000])
        #expect(distance.snapped(12_320, kind: .long) == 12_000)
        #expect(distance.snapped(12_600, kind: .long) == 13_000)
        #expect(distance.sliderValues(kind: .interval) == [10_000, 15_000, 20_000, 25_000, 30_000, 35_000])

        let longRun = try #require(BuiltInWorkoutTemplates.all.first { $0.kind == .long && $0.parameters.contains { $0.unit == .meters } })
        let builtIn = try #require(longRun.parameters.first { $0.unit == .meters })
        let values = builtIn.sliderValues(kind: longRun.kind)
        #expect(zip(values, values.dropFirst()).allSatisfy { $1 - $0 <= 1_000 + 1e-9 })
    }

    @Test("durations grow in steps: 5 min under 100 min, then 10 min")
    func durations() {
        let easy = parameter(.minutes, 30 * 60...120 * 60, default: 45 * 60)
        let values = easy.sliderValues(kind: .easy)
        #expect(values.prefix(4) == [1_800, 2_100, 2_400, 2_700])
        #expect(values.suffix(3) == [6_000, 6_600, 7_200])
        #expect(easy.snapped(44 * 60, kind: .easy) == 45 * 60)
    }

    @Test("a range off the grid keeps its ends and its default; values are snapped inside the range")
    func offGrid() {
        let custom = parameter(.minutes, 450...1_200, default: 480)
        #expect(custom.sliderValues(kind: nil) == [450, 480, 540, 600, 900, 1_200])
        #expect(custom.snapped(10, kind: nil) == 450)
        #expect(custom.snapped(5_000, kind: nil) == 1_200)
        let sprint = parameter(.minutes, 6...20, default: 8)
        #expect(sprint.sliderValues(kind: .hills) == [6, 8, 10, 15, 20])
        let reps = parameter(.count, 4...10, default: 6)
        #expect(reps.snapped(7.6, kind: .interval) == 8)
    }

    @Test("a parameter with no range gets half to double its default, and at least a band of one")
    func rangeFallback() {
        let none = WorkoutTemplateParameter(key: "p", name: "P", unit: .count, defaultValue: 8)
        #expect(none.sliderRange == 4...16)
        let zero = WorkoutTemplateParameter(key: "p", name: "P", unit: .count, defaultValue: 0)
        #expect(zero.sliderRange == 0...1)
    }

    @Test("the editor snaps a typed default or range end to the grid of the template's kind, in its own unit")
    func editorSnaps() {
        #expect(WorkoutTemplateDraft.Parameter.snapped(12_320, unit: .meters, kind: .long) == 12_000)
        #expect(WorkoutTemplateDraft.Parameter.snapped(12_320, unit: .meters, kind: .tempo) == 10_000)
        #expect(WorkoutTemplateDraft.Parameter.snapped(43, unit: .minutes, kind: .easy) == 45)
        #expect(WorkoutTemplateDraft.Parameter.snapped(7.6, unit: .count, kind: .interval) == 8)
        #expect(WorkoutTemplateDraft.Parameter.snapped(0, unit: .minutes, kind: .easy) == 0)
    }

    @Test("a new plan's sliders start on an offered value, and an edited plan keeps what it was made with")
    @MainActor
    func seeding() throws {
        let duration = WorkoutTemplateParameter(key: "duration", name: "Duration", unit: .minutes, defaultValue: 600, range: 450...1200)
        let template = WorkoutTemplate(
            name: "Mine", sport: .running, parameters: [duration],
            blocks: [TemplateBlock(steps: [TemplateStep(kind: .work, goal: .time(.parameter("duration")))])]
        )
        let store = InMemoryStore()
        let model = TrainingModel(
            stores: StoreSet(
                activityStore: store, planStore: store, workoutStore: store,
                cycleStore: store, raceStore: store, athleteStore: store
            ),
            athlete: .fixture(restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        )
        let viewModel = PlannedWorkoutSheetViewModel(model: model, templates: [template], scheduler: nil)
        viewModel.selectedTemplate = template

        #expect(viewModel.parameterValues["duration"] == 600)
        #expect(viewModel.sliderValues(of: duration) == [450, 480, 540, 600, 900, 1_200])
        viewModel.setParameterValue(700, forKey: "duration")
        #expect(viewModel.parameterValues["duration"] == 600)
    }
}
