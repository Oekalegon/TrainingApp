import Foundation
import TrainingCore

/// The power card and its detail screen (IOS-131): running or cycling power over time, with the average, the maximum
/// held for 10 seconds and the normalized power (`PowerStats`), and how long was spent at each power.
///
/// No zones yet (decided 2026-12-14): the athlete has no threshold power, so the line has one colour, like pace.
public struct ActivityPower: Equatable, Sendable {
    /// One point of the line.
    public struct Point: Equatable, Sendable {
        /// Seconds since the activity began.
        public let elapsed: TimeInterval
        /// The power in watts.
        public let watts: Double
        /// The stretch between two pauses it belongs to: the line breaks between segments.
        public let segment: Int
    }

    /// One bin of the histogram: its lower end and the minutes spent in it.
    public struct Bin: Equatable, Sendable {
        public let watts: Double
        public let minutes: Double
    }

    /// The readings averaged down to at most ``ActivityChartData/maximumPoints``, in time order.
    public let points: [Point]
    /// The activity's duration in seconds: the time axis runs from 0 to this, like the other charts.
    public let duration: TimeInterval
    /// The average, maximum and normalized power.
    public let stats: PowerStats
    /// The histogram's bins from the lowest power to the highest, every ``binWatts`` and those without time too, with
    /// a bin of zero either side so the line falls to the axis.
    public let bins: [Bin]
    /// How wide a histogram bin is, in watts.
    public let binWatts: Double
    /// The points alone in their segment (a reading between two pauses), which the chart draws as dots since a line
    /// needs two points. Worked out once here rather than in the chart's `body`.
    public let lonePoints: [Point]

    /// The power of `activity`, or `nil` when it has fewer than two readings.
    ///
    /// - Parameters:
    ///   - activity: The completed activity.
    ///   - duration: Where the other charts' time axis ends, so they line up.
    public static func make(activity: Activity, duration: TimeInterval) -> ActivityPower? {
        let samples = (activity.powerSamples ?? [])
            .filter { $0.watts.isFinite && $0.watts >= 0 && $0.time >= activity.start }
            .sorted { $0.time < $1.time }
        guard samples.count > 1, let stats = PowerStats(samples: samples) else { return nil }
        let elapsed = samples.map { $0.time.timeIntervalSince(activity.start) }
        let end = max(duration, elapsed[elapsed.count - 1])
        let binWatts = activity.sport == .cycling ? 20.0 : 10.0
        let line = points(samples, elapsed: elapsed, end: end)
        let counts = Dictionary(line.map { ($0.segment, 1) }, uniquingKeysWith: +)
        return ActivityPower(
            points: line, duration: end, stats: stats, bins: bins(samples, binWatts: binWatts), binWatts: binWatts,
            lonePoints: line.filter { counts[$0.segment] == 1 })
    }

    /// The samples averaged into buckets of `end / maximumPoints` seconds (at least one), a new segment after a pause.
    private static func points(_ samples: [PowerSample], elapsed: [TimeInterval], end: TimeInterval) -> [Point] {
        let gap = ActivityChartData.gapThreshold(ofElapsed: elapsed)
        let bucket = max(end / Double(ActivityChartData.maximumPoints), 1)
        var points: [Point] = []
        var segment = 0
        var bucketIndex = Int(elapsed[0] / bucket)
        var elapsedSum = 0.0, wattsSum = 0.0, count = 0
        func flush() {
            guard count > 0 else { return }
            points.append(Point(elapsed: elapsedSum / Double(count), watts: wattsSum / Double(count), segment: segment))
            (elapsedSum, wattsSum, count) = (0, 0, 0)
        }
        for (index, sample) in samples.enumerated() {
            if index > 0, elapsed[index] - elapsed[index - 1] > gap {
                flush()
                segment += 1
            }
            let next = Int(elapsed[index] / bucket)
            if next != bucketIndex {
                flush()
                bucketIndex = next
            }
            elapsedSum += elapsed[index]
            wattsSum += sample.watts
            count += 1
        }
        flush()
        return points
    }

    /// Each sample counts for its window (``PowerSample/windowSeconds``). Readings above the 99th percentile of the
    /// time (a spike) are left out, so they don't stretch the axis; zeros (coasting) are kept.
    private static func bins(_ samples: [PowerSample], binWatts: Double) -> [Bin] {
        let sorted = samples.map(\.watts).sorted()
        // The lowest power with 99 % of the time at or below it: of a hundred samples the highest is left out, of
        // fewer none is.
        let upper = sorted[max(0, Int((Double(sorted.count) * 0.99).rounded(.up)) - 1)]
        let first = (sorted[0] / binWatts).rounded(.down)
        let last = (upper / binWatts).rounded(.down)
        var totals = [Double](repeating: 0, count: Int(last - first) + 1)
        for watts in sorted where watts <= upper {
            let index = Int((watts / binWatts).rounded(.down) - first)
            if totals.indices.contains(index) { totals[index] += PowerSample.windowSeconds }
        }
        var bins = first > 0 ? [Bin(watts: (first - 1) * binWatts, minutes: 0)] : []
        for (index, seconds) in totals.enumerated() {
            bins.append(Bin(watts: (first + Double(index)) * binWatts, minutes: seconds / 60))
        }
        bins.append(Bin(watts: (last + 1) * binWatts, minutes: 0))
        return bins
    }

    /// The power axis: from zero, as coasting is zero, up to the highest point rounded up to 50 W (at least 100 W).
    public var yDomain: ClosedRange<Double> {
        let high = points.map(\.watts).max() ?? 0
        return 0...max(((high + 10) / 50).rounded(.up) * 50, 100)
    }

    /// The histogram's axis, in watts: the bins' range and a bin's room past the last.
    public var histogramDomain: ClosedRange<Double> {
        (bins.first?.watts ?? 0)...((bins.last?.watts ?? 0) + binWatts)
    }

    /// The reading closest in time to `elapsed`, for the readout under a drag; `nil` without readings.
    public func nearestPoint(to elapsed: TimeInterval) -> Point? {
        points.min { abs($0.elapsed - elapsed) < abs($1.elapsed - elapsed) }
    }

    /// "245", a power rounded to the watt, for a figure with "W" after it.
    static func wattsNumber(_ watts: Double) -> String {
        "\(Int(watts.rounded()))"
    }

    /// "245 W", as a readout or VoiceOver says it.
    static func wattsText(_ watts: Double) -> String {
        "\(wattsNumber(watts)) W"
    }

    /// What VoiceOver hears for the histogram: where most of the time was spent and the range it covers, and the power
    /// marked on it, if any ("most time at 240 to 250 W, from 180 to 340 W").
    func spokenHistogram(marking markerWatts: Double? = nil) -> String {
        let withTime = bins.filter { $0.minutes > 0 }
        guard let most = withTime.max(by: { $0.minutes < $1.minutes }), let low = withTime.first, let high = withTime.last
        else { return "No power readings" }
        let peak = "most time at \(Self.wattsNumber(most.watts)) to \(Self.wattsText(most.watts + binWatts))"
        let range = "from \(Self.wattsNumber(low.watts)) to \(Self.wattsText(high.watts + binWatts))"
        return [peak, range, markerWatts.map { "marked at \(Self.wattsText($0))" }].compactMap { $0 }.joined(separator: ", ")
    }

    /// What VoiceOver hears for the line: the average, maximum and normalized power.
    var spokenSummary: String {
        var parts = ["average \(Self.wattsText(stats.averageWatts))", "maximum \(Self.wattsText(stats.maximumWatts))"]
        if let normalized = stats.normalizedWatts { parts.append("normalized \(Self.wattsText(normalized))") }
        return parts.joined(separator: ", ")
    }
}
