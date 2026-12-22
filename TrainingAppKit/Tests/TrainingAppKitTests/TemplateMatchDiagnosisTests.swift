import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Template match diagnosis (APP-76)")
struct TemplateMatchDiagnosisTests {
    private let template = WorkoutTemplate(
        name: "Easy run", sport: .running,
        parameters: [WorkoutTemplateParameter(key: "duration", name: "Duration", unit: .minutes, defaultValue: 1800)],
        blocks: [TemplateBlock(steps: [TemplateStep(kind: .work, goal: .time(.parameter("duration")), target: .heartRateZone(2))])])

    private func run(_ minutes: Double) throws -> StructuredWorkout {
        try template.instantiate(values: ["duration": minutes * 60])
    }

    @Test("the same template within 20 % matches, and just outside says by how much it differs")
    func tolerance() throws {
        #expect(TemplateMatchDiagnosis.diagnose(try run(40), against: try run(45)) == .matches)
        let result = TemplateMatchDiagnosis.diagnose(try run(35), against: try run(45))
        guard case .differs(let key, let candidate, let reference, let relative) = result else {
            Issue.record("expected a difference, got \(result)")
            return
        }
        #expect(key == "duration" && candidate == 2100 && reference == 2700)
        #expect(abs(relative - 0.222) < 0.001)
    }

    @Test("a workout without a template, or from another one, is told apart")
    func templates() throws {
        var manual = try run(45)
        manual.templateID = nil
        manual.parameterValues = nil
        #expect(TemplateMatchDiagnosis.diagnose(manual, against: try run(45)) == .noTemplate)
        var other = try run(45)
        other.templateID = UUID()
        #expect(TemplateMatchDiagnosis.diagnose(other, against: try run(45)) == .otherTemplate)
        var bare = try run(45)
        bare.parameterValues = nil
        #expect(TemplateMatchDiagnosis.diagnose(bare, against: try run(45)) == .noParameterValues)
    }

    @Test("workouts with other parameter keys can't be compared, and a value exactly 20 % apart still matches")
    func keysAndBoundary() throws {
        var other = try run(45)
        other.parameterValues = ["distance": 5000]
        #expect(TemplateMatchDiagnosis.diagnose(other, against: try run(45)) == .otherParameters)
        #expect(TemplateMatchDiagnosis.diagnose(try run(36), against: try run(45)) == .matches, "36 is 20 % under 45")
    }
}
