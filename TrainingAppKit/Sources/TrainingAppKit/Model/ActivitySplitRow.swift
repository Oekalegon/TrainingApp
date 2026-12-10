import Foundation
import TrainingCore

/// A split with the average heart rate over the time it took: one row of the splits table (IOS-138).
struct ActivitySplitRow: Identifiable, Equatable {
    let split: ActivitySplit
    /// The mean of the heart rate readings taken while the split was run, in beats per minute; `nil` without a reading.
    let averageBPM: Int?
    var id: Int { split.id }

    /// The rows of `splits`, each with the heart rate over the stretch of the activity it covered.
    ///
    /// - Parameters:
    ///   - splits: The splits in order.
    ///   - track: The distance over time the splits were cut from, which says when each began and ended.
    ///   - heartRate: The activity's heart rate readings, in any order.
    ///   - start: When the activity began, which the readings' times are measured from.
    /// - Returns: A row per split, in order; a split the track does not reach has no heart rate.
    static func make(
        splits: [ActivitySplit], track: ActivityDistanceTrack, heartRate: [HeartRateSample], start: Date
    ) -> [ActivitySplitRow] {
        let readings = heartRate.filter { $0.bpm.isFinite && $0.bpm > 0 }
            .map { (elapsed: $0.time.timeIntervalSince(start), bpm: $0.bpm) }
            .sorted { $0.elapsed < $1.elapsed }
        let spans = Dictionary(
            uniqueKeysWithValues: ActivitySplitsTimeChart.bars(of: splits, on: track).map { ($0.id, $0.start...$0.end) })
        return splits.map { split in
            guard let span = spans[split.id] else { return ActivitySplitRow(split: split, averageBPM: nil) }
            // A reading on the line between two splits belongs to the later one; the last split keeps its end.
            let isLast = split.id == splits.last?.id
            let inside = readings.filter { $0.elapsed >= span.lowerBound && ($0.elapsed < span.upperBound || (isLast && $0.elapsed == span.upperBound)) }
            guard !inside.isEmpty else { return ActivitySplitRow(split: split, averageBPM: nil) }
            let mean = inside.reduce(0) { $0 + $1.bpm } / Double(inside.count)
            return ActivitySplitRow(split: split, averageBPM: Int(mean.rounded()))
        }
    }
}
