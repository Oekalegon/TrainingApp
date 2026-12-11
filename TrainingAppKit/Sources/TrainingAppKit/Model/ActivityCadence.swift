import Foundation
import TrainingCore

/// The cadence line and figures of the running dynamics card (IOS-132): steps a minute over time, with the median and
/// the highest.
public struct ActivityCadence: Equatable, Sendable {
    /// One reading of the line.
    public struct Point: Equatable, Sendable {
        /// Seconds since the activity began.
        public let elapsed: TimeInterval
        /// Steps a minute.
        public let perMinute: Double
        /// Which unbroken stretch the point belongs to: a pause starts a new one.
        public let segment: Int
    }

    /// The readings in order, averaged down to at most ``ActivityChartData/maximumPoints``.
    public let points: [Point]
    /// The charts' time axis runs from 0 to this.
    public let duration: TimeInterval
    /// The median cadence, steps a minute.
    public let median: Double
    /// The highest cadence, steps a minute.
    public let maximum: Double
    /// The cadence axis, worked out once: the chart reads it twice on every render.
    let yDomain: ClosedRange<Double>

    /// The sports whose cadence is steps a minute; a ride's is revolutions and gets no running dynamics card.
    static func isStepCadence(_ sport: Sport) -> Bool {
        switch sport {
        case .running, .walking, .hiking: true
        default: false
        }
    }

    /// The cadence of `activity`, or `nil` for a sport without steps, or without enough samples to draw.
    ///
    /// - Parameters:
    ///   - activity: The completed activity.
    ///   - duration: Where the other charts' time axis ends, so they line up.
    static func make(activity: Activity, duration: TimeInterval) -> ActivityCadence? {
        guard isStepCadence(activity.sport) else { return nil }
        let samples = (activity.cadenceSamples ?? [])
            .filter { $0.perMinute.isFinite && $0.perMinute > 0 && $0.time >= activity.start }
            .sorted { $0.time < $1.time }
        guard samples.count > 1 else { return nil }
        let elapsed = samples.map { $0.time.timeIntervalSince(activity.start) }
        let gap = ActivityChartData.gapThreshold(ofElapsed: elapsed)
        let end = max(duration, elapsed[elapsed.count - 1])
        let bucket = max(end / Double(ActivityChartData.maximumPoints), 1)

        var points: [Point] = []
        var segment = 0
        var bucketIndex = Int(elapsed[0] / bucket)
        var elapsedSum = 0.0, valueSum = 0.0, count = 0
        func flush() {
            guard count > 0 else { return }
            points.append(Point(elapsed: elapsedSum / Double(count), perMinute: valueSum / Double(count), segment: segment))
            elapsedSum = 0
            valueSum = 0
            count = 0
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
            valueSum += sample.perMinute
            count += 1
        }
        flush()
        let values = samples.map(\.perMinute)
        return ActivityCadence(
            points: points, duration: end,
            median: activity.cadence?.median ?? Self.median(of: values),
            maximum: activity.cadence?.max ?? values.max() ?? 0,
            yDomain: domain(of: points.map(\.perMinute)))
    }

    /// The middle value, or the mean of the middle two.
    private static func median(of values: [Double]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// The cadence axis for `values`: the readings with some room, rounded outwards to tens, and at least
    /// ``minimumSpan`` tall, so a steady cadence doesn't look jumpy.
    private static func domain(of values: [Double]) -> ClosedRange<Double> {
        var low = values.min() ?? 0
        var high = values.max() ?? 0
        let short = minimumSpan - (high - low)
        if short > 0 {
            low -= short / 2
            high += short / 2
        }
        let lower = (low / 10).rounded(.down) * 10
        let upper = (high / 10).rounded(.up) * 10
        return lower...max(upper, lower + 10)
    }

    static let minimumSpan = 30.0

    /// "From 150 to 182 steps a minute, 168 median".
    var spokenSummary: String {
        let low = Int((points.map(\.perMinute).min() ?? 0).rounded())
        let high = Int(maximum.rounded())
        return "From \(low) to \(high) steps a minute, \(Int(median.rounded())) median"
    }
}
