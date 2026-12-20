import Foundation
import Observation
import TrainingCore

/// The Grade Curve screen's data (IOS-189): the cost curve grade-adjusted pace uses, the athlete's own scales of it, and
/// the weekly fits they come from.
///
/// Everything is worked out from the profile (`AthleteProfile.gradeCostFits`), which the kit writes when the weekly fit
/// has run, so the screen follows a fit that lands while it is open. Nothing here reads stored activities.
@Observable
@MainActor
final class GradeCurveViewModel {
    /// One point of a graph.
    struct Point: Identifiable, Equatable {
        let x: Double
        let value: Double
        var id: Double { x }
    }

    /// The two curves of the comparison graph, as cost factors against grade.
    struct CurvePoints: Equatable {
        let standard: [Point]
        let personal: [Point]
    }

    /// What the screen says about the curve in use.
    enum Status: Equatable {
        /// No fit has been made yet.
        case noFit
        /// The latest fit isn't clearly better than the standard curve, or the one before disagrees: the standard curve
        /// is used.
        case standard(latestIsBetter: Bool)
        /// The athlete's own curve has been in use since this day.
        case personal(since: Date)
    }

    /// The grades the comparison graph spans, as fractions: a 15 % descent to a 30 % climb, where the standard curve ends.
    static let gradeRange = -0.15...0.30

    private let model: TrainingModel

    init(model: TrainingModel) {
        self.model = model
    }

    /// Every weekly fit, oldest first.
    var fits: [GradeCostFitRecord] { model.athlete.gradeCostFits.sorted { $0.date < $1.date } }

    /// The latest fit, if any.
    var latest: GradeCostFitRecord? { fits.last }

    /// The curve in use on `date`.
    func current(asOf date: Date = .now) -> PersonalGradeCostModel { model.athlete.gradeCostModel(asOf: date) }

    /// What to tell the athlete about the curve in use.
    func status(asOf date: Date = .now) -> Status {
        guard let latest else { return .noFit }
        if let setting = model.athlete.gradeCostSettings.last(where: { $0.effectiveDate <= date }),
            setting.model != PersonalGradeCostModel()
        {
            return .personal(since: setting.effectiveDate)
        }
        return .standard(latestIsBetter: latest.isBetter)
    }

    /// The status as a sentence.
    func statusText(asOf date: Date = .now) -> String {
        switch status(asOf: date) {
        case .noFit:
            let weeks = TrainingModel.gradeCostWindowDays / 7
            return "No fit yet. The first one needs at least \(GradeCostFitter.minimumRuns) runs with heart rate and altitude in the last \(weeks) weeks, and is made once a week after an import."
        case .standard(let better):
            if better {
                return "The latest fit is clearly better than the standard curve. Your own curve starts when the next week's fit agrees with it."
            }
            // A scale at the edge of its range says the search chased noise, usually in the altitude; it is never counted.
            if let latest, latest.reachesLimit {
                return "The latest fit ended at the edge of the range a scale may take (±20 %), which usually means noise in the altitude readings, so it isn't trusted. The standard curve stays in use."
            }
            // With no scale fitted both curves are the standard one, so "no better" would only mean "nothing to compare".
            if let latest, !Self.hasEnoughSteepTime(latest.uphillSeconds), !Self.hasEnoughSteepTime(latest.downhillSeconds) {
                return "Not enough time on steep ground yet to fit your own curve: it needs 30 minutes on climbs above +4 % or on descents below −4 %. The standard curve stays in use."
            }
            return "The standard curve predicts your heart rate about as well as your own does, so it stays in use."
        case .personal(let since):
            return "Your own curve has been in use since \(since.formatted(date: .abbreviated, time: .omitted))."
        }
    }

    /// A scale as the percentage it changes the standard curve by: "+8 %" or "−5 %", "0 %" for 1.
    static func scaleText(_ scale: Double) -> String {
        let percent = (scale - 1) * 100
        guard abs(percent) >= 0.5 else { return "0 %" }
        let value = abs(percent).formatted(.number.precision(.fractionLength(0)))
        return "\(percent > 0 ? "+" : "−")\(value) %"
    }

    /// Whether a scale rests on enough time at its grades to have been fitted: 30 minutes.
    static func hasEnoughSteepTime(_ seconds: TimeInterval) -> Bool { seconds >= GradeCostFitter.minimumSteepSeconds }

    /// "12 min" for a time on steep ground.
    static func minutesText(_ seconds: TimeInterval) -> String { "\(Int((seconds / 60).rounded())) min" }

    /// The standard and the curve in use, as cost factors over ``gradeRange`` in steps of one percentage point.
    func curves(asOf date: Date = .now) -> CurvePoints {
        let standard = StandardGradeCostModel()
        let personal = current(asOf: date)
        let grades = stride(from: Self.gradeRange.lowerBound, through: Self.gradeRange.upperBound + 1e-9, by: 0.01)
        return CurvePoints(
            standard: grades.map { Point(x: $0 * 100, value: standard.costFactor(atGrade: $0)) },
            personal: grades.map { Point(x: $0 * 100, value: personal.costFactor(atGrade: $0)) })
    }

    /// The fitted uphill scale of each fit, against the fit's day.
    var uphillScales: [Point] { fits.map { Point(x: $0.date.timeIntervalSinceReferenceDate, value: $0.uphillScale) } }
    /// The fitted downhill scale of each fit, against the fit's day.
    var downhillScales: [Point] { fits.map { Point(x: $0.date.timeIntervalSinceReferenceDate, value: $0.downhillScale) } }

    /// What VoiceOver says for a scale graph: the first and the latest value.
    static func scaleSummary(_ name: String, _ points: [Point]) -> String {
        guard let first = points.first, let last = points.last else { return "\(name): no data" }
        let to = last.value.formatted(.number.precision(.fractionLength(2)))
        guard points.count > 1 else { return "\(name): \(to)" }
        let from = first.value.formatted(.number.precision(.fractionLength(2)))
        return "\(name): from \(from) to \(to) over \(points.count) weeks"
    }

    /// How fast the heart rate follows effort, as the athlete would read it: "40 s rising, 65 s falling".
    static func lagText(_ fit: GradeCostFitRecord) -> String {
        "\(Int(fit.riseSeconds.rounded())) s rising, \(Int(fit.fallSeconds.rounded())) s falling"
    }

    /// How well the fit predicted the held-back runs' heart rate, own curve against the standard one: "4.0 bpm against 5.0 bpm,
    /// 20 % lower". `nil` for a fit made before the errors were kept. A fit that was no better reads "no lower" or "3 % higher".
    static func errorText(_ fit: GradeCostFitRecord, spoken: Bool = false) -> String? {
        guard let own = fit.personalError, let standard = fit.standardError, let improvement = fit.improvement else { return nil }
        let unit = spoken ? "beats per minute" : "bpm"
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1))
        let percent = IntegerFormatStyle<Int>.number
        let points = Int((improvement * 100).rounded())
        let comparison = points == 0 ? "no different" : "\(abs(points).formatted(percent)) % \(points > 0 ? "lower" : "higher")"
        return "\(own.formatted(format)) \(unit) against \(standard.formatted(format)) \(unit), \(comparison)"
    }

    /// ``lagText(_:)`` for VoiceOver, with the unit in words: "40 seconds rising, 65 seconds falling".
    static func spokenLagText(_ fit: GradeCostFitRecord) -> String {
        "\(Int(fit.riseSeconds.rounded())) seconds rising, \(Int(fit.fallSeconds.rounded())) seconds falling"
    }
}
