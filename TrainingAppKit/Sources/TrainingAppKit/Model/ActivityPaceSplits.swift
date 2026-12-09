import Foundation
import TrainingCore

/// One split of an activity (IOS-124): a kilometre or mile (100 m swimming, 500 m rowing) and the time it took.
public struct ActivitySplit: Identifiable, Equatable, Sendable {
    /// The split's position from 1.
    public let id: Int
    /// The distance covered, in metres: the measure's unit, or less for the last split.
    public let meters: Double
    /// The time spent moving to cover it, in seconds. A pause in the recording adds nothing.
    public let seconds: Double
    /// The figure of the split in the measure's unit (a pace per unit, or a speed): over ``meters``, so a short last
    /// split is as comparable as any.
    public let value: Double
    /// Whether the split is shorter than the measure's unit: the last one.
    public let isPartial: Bool
}

extension ActivitySplit {
    /// The splits of `speed`, worked out from the speed samples (the Watch's own, where it records them, are WATCH-116).
    ///
    /// The distance is the speed integrated over time (trapezoid rule); a silence longer than the pace chart's gap
    /// (`ActivityChartData.gapThreshold(ofElapsed:)`) adds no distance and no time, like the details grid's moving time.
    /// A split ends where the integrated distance reaches a whole unit, so it is interpolated between two samples.
    ///
    /// - Parameters:
    ///   - speed: The activity's speed samples, in any order.
    ///   - measure: What a split covers, and how its figure is worked out.
    /// - Returns: The splits in order; empty without enough distance for one. The last, shorter than a unit, is kept
    ///   when it is at least ``minimumPartialFraction`` of one.
    public static func make(speed: [SpeedSample], measure: ActivityPaceMeasure) -> [ActivitySplit] {
        let samples = speed.filter { $0.metersPerSecond.isFinite && $0.metersPerSecond >= 0 }.sorted { $0.time < $1.time }
        guard samples.count > 1 else { return [] }
        let start = samples[0].time
        let gap = ActivityChartData.gapThreshold(ofElapsed: samples.map { $0.time.timeIntervalSince(start) })

        // The distance and moving time up to each sample.
        var meters = [0.0]
        var seconds = [0.0]
        for (previous, current) in zip(samples, samples.dropFirst()) {
            let dt = current.time.timeIntervalSince(previous.time)
            if dt > 0, dt <= gap {
                meters.append(meters[meters.count - 1] + (previous.metersPerSecond + current.metersPerSecond) / 2 * dt)
                seconds.append(seconds[seconds.count - 1] + dt)
            } else {
                meters.append(meters[meters.count - 1])
                seconds.append(seconds[seconds.count - 1])
            }
        }
        let total = meters[meters.count - 1]
        let unit = measure.unitMeters
        guard total >= unit * minimumPartialFraction else { return [] }

        /// The moving time at which `target` metres were covered.
        var cursor = 0
        func time(atMeters target: Double) -> Double {
            while cursor < meters.count - 1, meters[cursor + 1] < target { cursor += 1 }
            let next = min(cursor + 1, meters.count - 1)
            let span = meters[next] - meters[cursor]
            guard span > 0 else { return seconds[next] }
            return seconds[cursor] + (seconds[next] - seconds[cursor]) * (target - meters[cursor]) / span
        }

        var splits: [ActivitySplit] = []
        var covered = 0.0
        var previousTime = 0.0
        while covered < total {
            let end = min(covered + unit, total)
            let length = end - covered
            if length < unit * minimumPartialFraction { break }
            let endTime = time(atMeters: end)
            let taken = endTime - previousTime
            if let value = measure.value(meters: length, seconds: taken) {
                splits.append(ActivitySplit(
                    id: splits.count + 1, meters: length, seconds: taken, value: value, isPartial: length < unit - 0.5))
            }
            covered = end
            previousTime = endTime
        }
        return splits
    }

    /// The shortest last split that is kept, as a fraction of the unit: a few metres over a whole kilometre is no split.
    public static let minimumPartialFraction = 0.1
}
