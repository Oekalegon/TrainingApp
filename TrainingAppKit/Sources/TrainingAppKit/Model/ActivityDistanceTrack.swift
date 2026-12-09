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

    /// The elapsed seconds at which `meters` were covered, interpolated; `nil` for an empty track or a distance
    /// the track never reaches.
    func elapsed(atMeters target: Double) -> Double? {
        guard let last = meters.last, target >= 0, target <= last else { return nil }
        var low = 0
        var high = meters.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if meters[mid] < target { low = mid } else { high = mid }
        }
        let span = meters[high] - meters[low]
        guard span > 0 else { return elapsed[high] }
        return elapsed[low] + (elapsed[high] - elapsed[low]) * (target - meters[low]) / span
    }

    /// Round distances to mark on an axis, in metres: 100 m, 200 m, 400 m, 800 m, 1 km, 2 km, 5 km, 10 km, 20 km,
    /// 50 km... Miles use 0.1, 0.25, 0.5, 1, 2, 5, 10... mi.
    static func tickSteps(in system: DistanceSystem) -> [Double] {
        switch system {
        case .metric: [100, 200, 400, 500, 800, 1000, 2000, 2500, 5000, 10_000, 20_000, 25_000, 50_000, 100_000, 200_000, 500_000]
        case .imperial: [0.1, 0.25, 0.5, 1, 2, 5, 10, 20, 50, 100, 200, 500].map { $0 * 1609.344 }
        }
    }

    /// The round distances to mark, each with the time it was reached: the smallest step that gives no more than
    /// `maximumCount` of them, or the one before it if that would give only one (so a run isn't left with a single
    /// distance). None for an empty track or one shorter than the smallest step.
    func ticks(in system: DistanceSystem, maximumCount: Int = 5) -> [(elapsed: Double, meters: Double)] {
        let steps = Self.tickSteps(in: system)
        guard !isEmpty, let largest = steps.last else { return [] }
        var index = steps.firstIndex { Int(totalMeters / $0) <= maximumCount } ?? steps.count - 1
        if index > 0, Int(totalMeters / steps[index]) < 2 { index -= 1 }
        let step = index < steps.count ? steps[index] : largest
        var result: [(elapsed: Double, meters: Double)] = []
        var distance = step
        while distance <= totalMeters + 1e-6 {
            if let time = elapsed(atMeters: min(distance, totalMeters)) { result.append((time, distance)) }
            distance += step
        }
        return result
    }

    /// "0 km", "400 m", "5 km", "2.5 km" (or "0.5 mi", "3 mi"): a distance on an axis.
    static func axisText(meters: Double, in system: DistanceSystem, locale: Locale = .current) -> String {
        if meters == 0 { return system == .metric ? "0 km" : "0 mi" }
        if system == .metric, meters < 1000 { return "\(Int(meters.rounded())) m" }
        let value = system == .metric ? meters / 1000 : meters / 1609.344
        let unit = system == .metric ? "km" : "mi"
        return "\(value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))) \(unit)"
    }
}
