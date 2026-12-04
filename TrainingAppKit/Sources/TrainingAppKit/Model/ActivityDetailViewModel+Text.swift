import Foundation
import TrainingCore

/// How a completed workout's figures are written, on the iPhone's sheet and in the Mac's inspector.
extension ActivityDetailViewModel {
    /// The time moving.
    var durationText: String {
        Duration.seconds(summary.movingTime).formatted(.units(allowed: [.hours, .minutes, .seconds]))
    }

    func distanceText(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated))
    }

    /// The load, with a "~" when it is an estimate (MVP2-8).
    var loadText: String {
        let text = summary.load.value.formatted(.number.precision(.fractionLength(0)))
        return EstimateMarker.text(text, isEstimated: isLoadEstimated)
    }

    /// "12 min (27%)": the time in `zone` and its share.
    func zoneText(zone: Int) -> String {
        let seconds = summary.timeInZone.seconds[zone] ?? 0
        let duration = Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes]))
        let percent = summary.timeInZone.fraction(of: zone).formatted(.percent.precision(.fractionLength(0)))
        return "\(duration) (\(percent))"
    }

    /// The zones as the two-bucket 80/20 model (MVP1-48).
    var polarizedText: String {
        let split = summary.timeInZone.polarizedSplit
        let low = split.lowFraction.formatted(.percent.precision(.fractionLength(0)))
        let high = split.moderateToHighFraction.formatted(.percent.precision(.fractionLength(0)))
        return "\(low) low, \(high) moderate-to-high"
    }
}
