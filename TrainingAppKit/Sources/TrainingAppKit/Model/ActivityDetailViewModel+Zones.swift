import Foundation
import TrainingCore
import TrainingWatchKit

extension ActivityDetailViewModel {
    /// "2.7": the zone `bpm` falls in and how far through it, in the zones that applied when the activity started;
    /// "<1" under zone 1, and `nil` when the athlete's zones can't say. Worked out and written by the Watch's own
    /// zone dial (``ZoneBands``, ``ZoneDialText``), so the two can't count differently.
    func zoneValueText(bpm: Double, locale: Locale = .current) -> String? {
        guard let zoneBands, bpm.isFinite else { return nil }
        return ZoneDialText.positionValue(zoneBands.position(forHeartRate: bpm), locale: locale)
    }

    /// A row for each of zones 1...5, reached or not, with the ranges of the zones that applied when the activity
    /// started; empty without time in zones. A row for the time below zone 1 comes first when there is any, so the
    /// shares add up.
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
