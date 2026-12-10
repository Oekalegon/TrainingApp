import Foundation
import TrainingCore

/// One zone's row of the table on the activity screen's heart rate card: the zone's heart-rate range and the time spent
/// in it.
struct ActivityZoneRow: Identifiable, Equatable {
    var id: Int { zone?.rawValue ?? 0 }
    /// `nil` for the time below zone 1.
    let zone: HeartRateZone?
    /// The zone's range in bpm, below zone 1 from 0; `nil` when the athlete's zones can't say.
    let bpmRange: ClosedRange<Double>?
    let seconds: TimeInterval
    /// The zone's share of the time, below zone 1 included, as ``ActivityDetailViewModel/zoneText(zone:)`` writes it.
    let fraction: Double

    /// Whether the range has no lower end worth writing: the time below zone 1, and a zone 1 that starts at 0, as
    /// the lactate threshold method's does.
    var isOpenBelow: Bool {
        zone == nil || (bpmRange?.lowerBound ?? 1) < 0.5
    }

    /// "120–133 bpm", "< 120 bpm" where ``isOpenBelow``, or "–" without a range.
    var rangeText: String {
        guard let bpmRange else { return "–" }
        guard !isOpenBelow else { return "< \(Int(bpmRange.upperBound.rounded())) bpm" }
        return "\(Int(bpmRange.lowerBound.rounded()))–\(Int(bpmRange.upperBound.rounded())) bpm"
    }

    /// "Zone 2", or "Below Zone 1".
    var title: String {
        zone.map { "Zone \($0.rawValue)" } ?? "Below Zone 1"
    }

    var percentText: String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }
}
