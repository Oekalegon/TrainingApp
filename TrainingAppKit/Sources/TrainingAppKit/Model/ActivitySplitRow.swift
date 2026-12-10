import Foundation
import TrainingCore

/// A split with the stretch of the activity it covered and the average heart rate over it: one bar of the splits chart
/// and one row of the splits table (IOS-138), so the two always agree on where a split was.
struct ActivitySplitRow: Identifiable, Equatable {
    let split: ActivitySplit
    /// The seconds since the activity began at which the split started and ended; `nil` when the distance track does not
    /// reach it.
    let span: ClosedRange<Double>?
    /// The mean of the heart rate readings taken while the split was run, in beats per minute; `nil` without a reading.
    let averageBPM: Int?
    var id: Int { split.id }

    /// The rows of `splits`, each with where it was run and the heart rate over it.
    ///
    /// - Parameters:
    ///   - splits: The splits in order.
    ///   - track: The distance over time the splits were cut from, which says when each began and ended.
    ///   - heartRate: The activity's heart rate readings, in any order.
    ///   - start: When the activity began, which the readings' times are measured from.
    /// - Returns: A row per split, in order; a split the track does not reach has no span and no heart rate.
    static func make(
        splits: [ActivitySplit], track: ActivityDistanceTrack, heartRate: [HeartRateSample], start: Date
    ) -> [ActivitySplitRow] {
        let readings = heartRate.filter { $0.bpm.isFinite && $0.bpm > 0 }
            .map { (elapsed: $0.time.timeIntervalSince(start), bpm: $0.bpm) }
            .sorted { $0.elapsed < $1.elapsed }
        var covered = 0.0
        return splits.map { split in
            let end = covered + split.meters
            defer { covered = end }
            guard let from = track.elapsed(atMeters: covered), let to = track.elapsed(atMeters: min(end, track.totalMeters)),
                  to > from
            else { return ActivitySplitRow(split: split, span: nil, averageBPM: nil) }
            // A reading on the line between two splits belongs to the later one; the last split keeps its end.
            let isLast = split.id == splits.last?.id
            let inside = readings.filter { $0.elapsed >= from && ($0.elapsed < to || (isLast && $0.elapsed == to)) }
            let mean = inside.isEmpty ? nil : Int((inside.reduce(0) { $0 + $1.bpm } / Double(inside.count)).rounded())
            return ActivitySplitRow(split: split, span: from...to, averageBPM: mean)
        }
    }
}
