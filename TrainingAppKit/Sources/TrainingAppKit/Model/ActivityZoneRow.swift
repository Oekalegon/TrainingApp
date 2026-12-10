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

    /// "120–133 bpm", "< 120 bpm" below zone 1, or "–" without a range.
    var rangeText: String {
        guard let bpmRange else { return "–" }
        guard zone != nil else { return "< \(Int(bpmRange.upperBound.rounded())) bpm" }
        return "\(Int(bpmRange.lowerBound.rounded()))–\(Int(bpmRange.upperBound.rounded())) bpm"
    }

    var percentText: String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }
}

extension ActivityDetailViewModel {
    /// "2.7": the zone `bpm` falls in and how far through it, in the zones that applied when the activity started;
    /// "<1" under zone 1, and `nil` when the athlete's zones can't say.
    func zoneValueText(bpm: Double, locale: Locale = .current) -> String? {
        guard let boundaries = heartRateHistogram.zoneBoundariesBPM, boundaries.count == 6, bpm.isFinite else {
            return nil
        }
        guard bpm >= boundaries[0] else { return "<1" }
        let zone = (1...5).last { bpm >= boundaries[$0 - 1] } ?? 1
        let through = (bpm - boundaries[zone - 1]) / max(boundaries[zone] - boundaries[zone - 1], 1)
        // Cut off rather than rounded, so 2.97 isn't written as zone 3; at the maximum and over it stays 5.9.
        let tenths = min((through * 10 + 1e-6).rounded(.down), 9)
        let value = Double(zone) + tenths / 10
        return value.formatted(.number.precision(.fractionLength(1)).locale(locale))
    }

    /// A row for each of zones 1...5, reached or not, with the ranges of the zones that applied when the activity
    /// started; empty without time in zones.
    /// A row for the time below zone 1 comes first when there is any, so the shares add up.
    var heartRateZoneRows: [ActivityZoneRow] {
        guard summary.timeInZone.total > 0 else { return [] }
        let boundaries = heartRateHistogram.zoneBoundariesBPM.flatMap { $0.count == 6 ? $0 : nil }
        let zones = HeartRateZone.allCases.map { zone in
            ActivityZoneRow(
                zone: zone,
                bpmRange: boundaries.map { $0[zone.rawValue - 1]...$0[zone.rawValue] },
                seconds: summary.timeInZone.seconds[zone.rawValue] ?? 0,
                fraction: summary.timeInZone.fraction(of: zone.rawValue))
        }
        let secondsBelow = summary.timeInZone.seconds[0] ?? 0
        guard secondsBelow > 0 else { return zones }
        let below = ActivityZoneRow(
            zone: nil, bpmRange: boundaries.map { 0...$0[0] }, seconds: secondsBelow,
            fraction: summary.timeInZone.fraction(of: 0))
        return [below] + zones
    }
}
