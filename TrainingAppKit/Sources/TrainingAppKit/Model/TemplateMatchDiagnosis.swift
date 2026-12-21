import Foundation
import TrainingCore

/// Why one done workout does or does not count as a match for another in Matched Workouts (APP-76): the same test as
/// TrainingKit's `TemplateProgression.matches`, with the reason written out, for the Developer screen.
enum TemplateMatchDiagnosis: Equatable {
    case matches
    case noTemplate
    case otherTemplate
    case noParameterValues
    case otherParameters
    /// The first parameter outside the tolerance, with how far the two values are apart relative to the larger.
    case differs(key: String, candidate: Double, reference: Double, relativeDifference: Double)

    /// - Parameters:
    ///   - candidate: The workout being asked about.
    ///   - reference: The workout it is compared with.
    ///   - tolerance: The share of the larger value two values may differ by.
    static func diagnose(
        _ candidate: StructuredWorkout, against reference: StructuredWorkout, tolerance: Double = TemplateProgression.defaultTolerance
    ) -> TemplateMatchDiagnosis {
        guard let template = reference.templateID else { return .noTemplate }
        guard candidate.templateID == template else { return candidate.templateID == nil ? .noTemplate : .otherTemplate }
        guard let wanted = reference.parameterValues, let values = candidate.parameterValues else { return .noParameterValues }
        guard Set(wanted.keys) == Set(values.keys) else { return .otherParameters }
        for key in wanted.keys.sorted() {
            guard let target = wanted[key], let value = values[key] else { return .otherParameters }
            let larger = max(abs(value), abs(target))
            if abs(value - target) > larger * tolerance + 1e-9 {
                return .differs(key: key, candidate: value, reference: target, relativeDifference: abs(value - target) / larger)
            }
        }
        return .matches
    }

    /// One line saying the result.
    var text: String {
        switch self {
        case .matches: "Matches"
        case .noTemplate: "No template"
        case .otherTemplate: "Another template"
        case .noParameterValues: "No parameter values stored"
        case .otherParameters: "Different parameters"
        case .differs(let key, let candidate, let reference, let relative):
            "\(key) \(Self.number(candidate)) against \(Self.number(reference)), \(Int((relative * 100).rounded())) % apart"
        }
    }

    private static func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
}
