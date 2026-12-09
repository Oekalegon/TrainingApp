import Foundation
import TrainingCore

/// How much of an activity was spent at each pace or speed (IOS-124): the histogram of the pace detail screen, a
/// continuous line like the heart rate one, but without zones.
public struct ActivityPaceHistogram: Equatable, Sendable {
    /// One point of the line: a bin and the minutes spent in it.
    public struct Bin: Equatable, Sendable {
        /// The bin's lower end in the measure's unit: seconds for a pace, kilometres (miles) an hour for speed.
        public let value: Double
        public let minutes: Double
    }

    /// The bins from the lowest value to the highest, every one of ``ActivityPaceMeasure/binWidth`` and those without
    /// time too, so the line falls to zero between two humps and either side of them.
    public let bins: [Bin]
    /// The range the chart's axis covers, in the measure's unit, with a bin's room of zero either side.
    public let domain: ClosedRange<Double>

    /// The histogram of the readings in `chartData`, or `nil` when there are none.
    ///
    /// Each reading counts for the time to the next one in its segment (the last one for as long as the one before
    /// it). The readings outside the middle 96% of the time (a walk, a spike of GPS) are left out, so they don't
    /// stretch the axis into a flat line.
    ///
    /// - Parameters:
    ///   - chartData: The activity's pace readings; their unclamped values are used.
    ///   - measure: The unit the bins are in.
    public static func make(chartData: ActivityChartData, measure: ActivityPaceMeasure) -> ActivityPaceHistogram? {
        let points = chartData.pace
        guard points.count > 1 else { return nil }
        // The time each reading stands for.
        var weighted: [(value: Double, seconds: Double)] = []
        for (index, point) in points.enumerated() {
            let raw = point.unclamped ?? point.value
            guard raw.isFinite, raw > 0 else { continue }
            var seconds: Double?
            if index + 1 < points.count, points[index + 1].segment == point.segment {
                seconds = points[index + 1].elapsed - point.elapsed
            } else if index > 0, points[index - 1].segment == point.segment {
                seconds = point.elapsed - points[index - 1].elapsed
            }
            guard let seconds, seconds > 0 else { continue }
            weighted.append((measure.value(secondsPerKilometer: raw), seconds))
        }
        guard !weighted.isEmpty else { return nil }

        weighted.sort { $0.value < $1.value }
        let total = weighted.reduce(0) { $0 + $1.seconds }
        var lower = weighted[0].value
        var upper = weighted[weighted.count - 1].value
        var running = 0.0
        var foundLower = false
        for item in weighted {
            running += item.seconds
            if !foundLower, running >= total * 0.02 { lower = item.value; foundLower = true }
            if running >= total * 0.98 { upper = item.value; break }
        }

        let width = measure.binWidth
        let first = (lower / width).rounded(.down)
        let last = (upper / width).rounded(.down)
        var totals = [Double](repeating: 0, count: Int(last - first) + 1)
        for item in weighted where item.value >= lower && item.value <= upper {
            let index = Int((item.value / width).rounded(.down) - first)
            if totals.indices.contains(index) { totals[index] += item.seconds }
        }
        // A bin of zero either side, for the line to fall to.
        var bins = [Bin(value: (first - 1) * width, minutes: 0)]
        for (index, seconds) in totals.enumerated() {
            bins.append(Bin(value: (first + Double(index)) * width, minutes: seconds / 60))
        }
        bins.append(Bin(value: (last + 1) * width, minutes: 0))
        return ActivityPaceHistogram(bins: bins, domain: bins[0].value...(bins[bins.count - 1].value + width))
    }
}
