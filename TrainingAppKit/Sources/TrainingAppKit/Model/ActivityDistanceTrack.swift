import Foundation
import TrainingCore

/// The distance covered over the time of an activity, integrated from its speed samples: what the splits (IOS-124) are
/// cut from, and what the charts' time axis writes under each time as a distance.
///
/// The speed is integrated with the trapezoid rule; a silence longer than the pace chart's gap
/// (`ActivityChartData.gapThreshold(ofElapsed:)`) adds neither distance nor moving time.
struct ActivityDistanceTrack: Equatable, Sendable {
    /// Seconds since the activity began, per speed sample, in order.
    let elapsed: [Double]
    /// The metres covered up to each sample.
    let meters: [Double]
    /// The seconds spent moving up to each sample (not counting a gap).
    let movingSeconds: [Double]

    /// The track of `speed` (in any order) for an activity that began at `start`; empty with fewer than two usable samples.
    init(speed: [SpeedSample], start: Date) {
        let samples = speed.filter { $0.metersPerSecond.isFinite && $0.metersPerSecond >= 0 }.sorted { $0.time < $1.time }
        guard samples.count > 1 else {
            elapsed = []
            meters = []
            movingSeconds = []
            return
        }
        let times = samples.map { $0.time.timeIntervalSince(start) }
        let gap = ActivityChartData.gapThreshold(ofElapsed: times)
        var meters = [0.0]
        var moving = [0.0]
        for index in samples.indices.dropFirst() {
            let dt = times[index] - times[index - 1]
            if dt > 0, dt <= gap {
                meters.append(meters[index - 1] + (samples[index - 1].metersPerSecond + samples[index].metersPerSecond) / 2 * dt)
                moving.append(moving[index - 1] + dt)
            } else {
                meters.append(meters[index - 1])
                moving.append(moving[index - 1])
            }
        }
        elapsed = times
        self.meters = meters
        movingSeconds = moving
    }

    var isEmpty: Bool { elapsed.isEmpty }
    /// The metres covered over the whole track.
    var totalMeters: Double { meters.last ?? 0 }

    /// The metres covered `seconds` into the activity, interpolated and held at the ends; `nil` for an empty track.
    func meters(atElapsed seconds: Double) -> Double? {
        guard let first = elapsed.first, let last = elapsed.last else { return nil }
        if seconds <= first { return 0 }
        if seconds >= last { return totalMeters }
        var low = 0
        var high = elapsed.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if elapsed[mid] <= seconds { low = mid } else { high = mid }
        }
        let span = elapsed[high] - elapsed[low]
        guard span > 0 else { return meters[high] }
        return meters[low] + (meters[high] - meters[low]) * (seconds - elapsed[low]) / span
    }

    /// "0 km", "4.2 km", "12 km" (or "mi"): the distance a time axis writes under a time. One decimal under 10.
    static func axisText(meters: Double, in system: DistanceSystem) -> String {
        let value = system == .metric ? meters / 1000 : meters / 1609.344
        let unit = system == .metric ? "km" : "mi"
        let digits = value < 10 && value > 0 ? 1 : 0
        return "\(value.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "en_GB")))) \(unit)"
    }
}
