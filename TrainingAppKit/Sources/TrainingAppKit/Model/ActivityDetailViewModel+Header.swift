import Foundation
import TrainingCore

/// What the activity screen's header and details grid say beyond the figures themselves (IOS-118).
extension ActivityDetailViewModel {
    /// The sport under the name. The sport's name is left out where it is the name already (an activity without a
    /// plan), keeping only its venue.
    ///
    /// - Parameters:
    ///   - sport: The sport the screen shows, which the athlete may have changed since it opened.
    ///   - venue: The venue the screen shows.
    func headerSport(_ sport: Sport, venue: Venue?) -> String? {
        title == sport.displayName ? venue?.displayName : sport.displayName(venue: venue)
    }

    /// Where an estimated load comes from, or why there is none, under the details grid (MVP2-8); `nil` for a load
    /// measured from heart rate.
    var loadFootnote: String? {
        if summary.load.confidence <= 0 { return "Load could not be computed for this activity." }
        if isLoadFromPerceivedEffort { return "Load estimated from relative effort rather than heart rate." }
        if isLoadEstimated { return "Load is an estimate." }
        return nil
    }

    /// How long a heart rate has to be held to count as the maximum, in seconds.
    static let sustainedWindow: TimeInterval = 10

    /// The highest average heart rate over any ``sustainedWindow`` of the samples. A wrist sensor now and then reads
    /// a single beat far too high; averaged over a few seconds such a spike no longer stands out, which keeps the
    /// grid's maximum in line with the heart-rate chart, whose points are averages too. Samples further apart than the
    /// window each count alone.
    ///
    /// - Returns: `nil` without a usable sample.
    static func sustainedMaximum(of samples: [HeartRateSample]) -> Double? {
        let readings = samples
            .filter { $0.bpm.isFinite && $0.bpm > 0 }
            .sorted { $0.time < $1.time }
        guard !readings.isEmpty else { return nil }
        var maximum = 0.0
        var first = 0
        var sum = 0.0
        for (index, reading) in readings.enumerated() {
            sum += reading.bpm
            while reading.time.timeIntervalSince(readings[first].time) > sustainedWindow {
                sum -= readings[first].bpm
                first += 1
            }
            maximum = max(maximum, sum / Double(index - first + 1))
        }
        return maximum
    }

    /// The weather figures under the date (IOS-137): only for an outdoor activity, following the sport and venue as the
    /// athlete has set them, with a moon where it was dark at the start.
    func weatherLine(sport: Sport, venue: Venue?, locale: Locale = .autoupdatingCurrent) -> ActivityWeatherLine? {
        guard ActivityWeatherLine.isShown(sport: sport, venue: venue) else { return nil }
        return ActivityWeatherLine(activity.weather, isNight: startedAtNight, locale: locale)
    }

    /// Whether it was dark when the activity started, by the sun where it took place: the weather's moon, and the
    /// automatic map type's dark map (IOS-149).
    var startedAtNight: Bool {
        Daylight.isNight(at: activity.start, bounds: activity.geographicBounds, timeZone: timeZone)
    }
}
