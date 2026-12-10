import Foundation
import TrainingCore

/// What ``ActivityDetailViewModel`` works out on first use and keeps: from the speed samples (IOS-124, IOS-140) and the
/// plan comparison (IOS-126).
///
/// The view model is a struct, so the results live in this reference: copies of the view model share them. It is used
/// from the main actor (the views' bodies); the lock only keeps a stray background read honest. The lock is not
/// reentrant, so a `make` closure must not ask this cache for anything.
final class ActivityPaceCache: @unchecked Sendable {
    private let lock = NSLock()
    private var splitsByMeasure: [String: [ActivitySplit]] = [:]
    private var histogramsByMeasure: [String: ActivityPaceHistogram?] = [:]
    private var ticksBySystem: [String: [(elapsed: Double, meters: Double)]] = [:]
    private var planComparison: ActivityPlanComparison??
    private var runningEfforts: [BestEffort]?
    private var rowsByMeasure: [String: [ActivitySplitRow]] = [:]

    /// The splits kept for `measure`, or `make()`'s, kept.
    func splits(for measure: ActivityPaceMeasure, make: () -> [ActivitySplit]) -> [ActivitySplit] {
        cached(&splitsByMeasure, key: Self.key(measure), make: make)
    }

    /// The split table rows kept for `measure`, or `make()`'s, kept.
    func rows(for measure: ActivityPaceMeasure, make: () -> [ActivitySplitRow]) -> [ActivitySplitRow] {
        cached(&rowsByMeasure, key: Self.key(measure), make: make)
    }

    /// The histogram kept for `measure` (`nil` kept too), or `make()`'s, kept.
    func histogram(for measure: ActivityPaceMeasure, make: () -> ActivityPaceHistogram?) -> ActivityPaceHistogram? {
        cached(&histogramsByMeasure, key: Self.key(measure), make: make)
    }

    /// The ticks kept for `system`, or `make()`'s, kept.
    func ticks(for system: DistanceSystem, make: () -> [(elapsed: Double, meters: Double)]) -> [(elapsed: Double, meters: Double)] {
        cached(&ticksBySystem, key: "\(system)", make: make)
    }

    /// The plan comparison kept (`nil` kept too), or `make()`'s, kept.
    func comparison(make: () -> ActivityPlanComparison?) -> ActivityPlanComparison? {
        lock.lock()
        defer { lock.unlock() }
        if let kept = planComparison { return kept }
        let value = make()
        planComparison = .some(value)
        return value
    }

    /// The best efforts kept for an activity that had none stored, or `make()`'s, kept.
    func bestEfforts(make: () -> [BestEffort]) -> [BestEffort] {
        lock.lock()
        defer { lock.unlock() }
        if let kept = runningEfforts { return kept }
        let value = make()
        runningEfforts = value
        return value
    }

    /// Everything a measure changes: its style, its unit and its bin width.
    private static func key(_ measure: ActivityPaceMeasure) -> String {
        "\(measure.style)|\(measure.unitMeters)|\(measure.binWidth)"
    }

    private func cached<Value>(_ store: inout [String: Value], key: String, make: () -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        if let value = store[key] { return value }
        let value = make()
        store[key] = value
        return value
    }
}
