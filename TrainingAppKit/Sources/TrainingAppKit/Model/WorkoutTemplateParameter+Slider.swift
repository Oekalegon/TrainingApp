import Foundation
import TrainingCore

/// How a template parameter is tuned on a slider (MVP2-106, MVP2-163), shared by the planned-workout sheet on the iPhone and
/// the Mac, so the value always lands on something the athlete would plan: 40 or 45 minutes, 12 or 13 km, never 12.32 km.
extension WorkoutTemplateParameter {
    /// The slider's bounds: the template's own range, else half to double the default, floored to a
    /// band at least 1 wide so a default of 0 doesn't give a degenerate `0...0` slider.
    var sliderRange: ClosedRange<Double> {
        guard let declaredRange = range else {
            let lower = defaultValue / 2
            let upper = max(defaultValue * 2, lower + 1)
            return lower...upper
        }
        return declaredRange
    }

    /// The values the slider offers, ascending, one notch each (MVP2-163, MVP5-166): TrainingKit's ``ParameterGrid`` for the
    /// kind of workout inside ``sliderRange`` (durations by 5 s, 30 s, 1 min, 5 min and 10 min as they grow; distances by 50 m
    /// to 5 km, a long run's by 1 km from 3 km), plus both ends of the range and the template's default, so nothing the
    /// template says can't be reached (a range of 7.5 to 20 minutes offers 7:30, 10, 15 and 20 minutes; an 8-second sprint
    /// keeps its 8 seconds).
    ///
    /// - Parameter kind: The kind of the template the parameter belongs to; `nil` for the grid without a kind.
    func sliderValues(kind: WorkoutKind?) -> [Double] {
        let range = sliderRange
        let grid = ParameterGrid.values(in: range, unit: unit, kind: kind)
        var values = grid + [range.lowerBound, range.upperBound]
        if range.contains(defaultValue) { values.append(defaultValue) }
        values.sort()
        return values.reduce(into: []) { kept, value in
            if let last = kept.last, abs(last - value) < 1e-9 { return }
            kept.append(value)
        }
    }

    /// `value` moved to the nearest of ``sliderValues(kind:)`` (the lower one on a tie), so kept inside the range.
    ///
    /// - Parameters:
    ///   - value: A value, e.g. a stored one from before the slider had these steps (a long run of 12.32 km).
    ///   - kind: The kind of the template the parameter belongs to.
    func snapped(_ value: Double, kind: WorkoutKind?) -> Double {
        let values = sliderValues(kind: kind)
        return values.reduce(values[0]) { abs($1 - value) < abs($0 - value) - 1e-9 ? $1 : $0 }
    }
}
