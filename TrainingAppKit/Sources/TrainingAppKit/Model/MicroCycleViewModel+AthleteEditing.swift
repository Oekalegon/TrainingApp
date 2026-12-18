import Foundation
import TrainingCore

/// The athlete's own changes to their profile (MVP2-132), from the More tab's screens. Each goes
/// through `TrainingModel.updateAthlete(asOf:_:)`, which saves before it assigns, queues behind
/// imports and other updates, and invalidates the fitness-metrics cache from the earliest changed
/// date; so a failed save changes nothing and these report it by returning `false`.
extension MicroCycleViewModel {
    /// Sets the athlete's picture, or removes it with `nil`. The data should already be small (see
    /// ``AvatarImageProcessor``): it's stored in the profile, which travels with the athlete.
    ///
    /// - Parameter imageData: The encoded image, or `nil` for none.
    /// - Returns: Whether the profile was saved.
    public func setAthleteAvatar(_ imageData: Data?, asOf today: Date = .now) async -> Bool {
        await applyAthleteChange(asOf: today) { $0.avatarImageData = imageData }
    }

    /// Sets the athlete's height, or removes it with `nil` (IOS-154). A height outside the profile's range
    /// (`AthleteProfile.shortestHeightCentimeters` to `tallestHeightCentimeters`) is saved as none, since the profile
    /// checks a height on assignment too, and that removes one already on record while this reports success: check a
    /// typed text with ``AthleteViewModel/heightEntry(from:in:)`` first, as the Personal Information screen does.
    ///
    /// - Parameter centimeters: The height in centimetres, or `nil` for none.
    /// - Returns: Whether the profile was saved.
    public func setAthleteHeight(centimeters: Double?, asOf today: Date = .now) async -> Bool {
        await applyAthleteChange(asOf: today) { $0.heightCentimeters = centimeters }
    }

    /// Renames the athlete. Surrounding whitespace is dropped, and an empty name is allowed: the
    /// screens then show "Athlete".
    ///
    /// - Returns: Whether the profile was saved.
    public func setAthleteName(_ name: String, asOf today: Date = .now) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return await applyAthleteChange(asOf: today) { $0.name = trimmed }
    }

    /// Sets the athlete's main sport and where they usually do it (MVP2-151): the sport stats lead with
    /// it, and a new planned workout starts with the venue. A venue the sport doesn't offer is dropped.
    ///
    /// - Returns: Whether the profile was saved.
    public func setAthleteMainSport(_ sport: Sport, venue: Venue?, asOf today: Date = .now) async -> Bool {
        let allowed = venue.flatMap { Venue.choices(for: sport).contains($0) ? $0 : nil }
        return await applyAthleteChange(asOf: today) {
            $0.mainSport = sport
            $0.mainVenue = allowed
        }
    }

    /// Sets when the athlete can run (MVP5-105). It's the athlete's own setting, kept on the profile
    /// and reused by every new plan, not stored per plan.
    ///
    /// - Parameter availability: The free slots per weekday.
    /// - Returns: Whether the profile was saved.
    public func setRunAvailability(_ availability: RunAvailability, asOf today: Date = .now) async -> Bool {
        await applyAthleteChange(asOf: today) { $0.runAvailability = availability }
    }

    /// Records heart-rate settings from a date, replacing the entry for that day.
    ///
    /// - Parameter settings: Resting and maximum heart rate, lactate threshold and zone method.
    /// - Returns: Whether the profile was saved.
    public func recordHeartRateSettings(_ settings: HeartRateZoneSettings, asOf today: Date = .now) async -> Bool {
        await applyAthleteChange(asOf: today) { $0.recordingHeartRateSettings(settings) }
    }

    /// Removes the heart-rate settings entry for a day; the last entry stays.
    ///
    /// - Returns: Whether the profile was saved.
    public func removeHeartRateSettings(on date: Date, asOf today: Date = .now) async -> Bool {
        await applyAthleteChange(asOf: today) { $0.removingHeartRateSettings(on: date) }
    }

    /// Records a threshold pace from a date, keeping the zone multipliers of the model in effect then.
    ///
    /// - Parameters:
    ///   - thresholdPaceSecondsPerKilometer: The pace, in seconds per kilometer.
    ///   - date: The day it takes effect.
    /// - Returns: Whether the profile was saved.
    public func recordThresholdPace(
        secondsPerKilometer thresholdPaceSecondsPerKilometer: Double, from date: Date, asOf today: Date = .now
    ) async -> Bool {
        await applyAthleteChange(asOf: today) { athlete in
            let base = athlete.paceModel(asOf: date)
            return athlete.recordingPaceModel(
                PaceModel(
                    thresholdPaceSecondsPerKilometer: thresholdPaceSecondsPerKilometer,
                    zonePaceMultipliers: base.zonePaceMultipliers
                ),
                from: date
            )
        }
    }

    /// Removes the pace entry for a day; the last entry stays.
    ///
    /// - Returns: Whether the profile was saved.
    public func removePaceSettings(on date: Date, asOf today: Date = .now) async -> Bool {
        await applyAthleteChange(asOf: today) { $0.removingPaceSettings(on: date) }
    }

    /// Records a threshold power from a date for a sport and power source (IOS-180), replacing the entry of that sport
    /// and source for the same day. A value that isn't a positive number of watts is refused by the profile and nothing
    /// changes.
    ///
    /// - Parameter settings: The threshold, its sport and source, and the date it takes effect.
    /// - Returns: Whether the profile was saved.
    public func recordPowerThreshold(_ settings: PowerThresholdSettings, asOf today: Date = .now) async -> Bool {
        await applyAthleteChange(asOf: today) { $0.recordingPowerThreshold(settings) }
    }

    /// Removes the threshold power entry of a sport and power source for a day.
    ///
    /// - Returns: Whether the profile was saved.
    public func removePowerThreshold(
        sport: Sport, source powerSource: PowerSource, on date: Date, asOf today: Date = .now
    ) async -> Bool {
        await applyAthleteChange(asOf: today) { athlete in
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = athlete.timeZone
            athlete.powerThresholdHistory.removeAll {
                $0.sport == sport && $0.powerSource == powerSource && calendar.isDate($0.effectiveDate, inSameDayAs: date)
            }
        }
    }

    /// Turns following HealthKit's resting heart rate on or off. Turning it on imports straight away,
    /// so the reading applies without waiting for the next refresh.
    ///
    /// - Returns: Whether the profile was saved.
    public func setUsesHealthKitRestingHeartRate(_ isOn: Bool, asOf today: Date = .now) async -> Bool {
        let saved = await applyAthleteChange(asOf: today) { $0.usesHealthKitRestingHeartRate = isOn }
        if saved, isOn {
            await refresh(asOf: today)
        }
        return saved
    }

    /// Changes the day the week starts on. The displayed week moves to the one that contains it under
    /// the new start, and everything is reloaded: weekly statistics regroup, and the fitness history
    /// is rebuilt.
    ///
    /// - Returns: Whether the profile was saved.
    public func setWeekStartsOn(_ weekday: Weekday, asOf today: Date = .now) async -> Bool {
        let saved = await applyAthleteChange(asOf: today) { $0.weekStartsOn = weekday }
        if saved { await realignAfterCalendarChange(asOf: today) }
        return saved
    }

    /// Changes the time zone every day is grouped by. The displayed week moves to the one that
    /// contains it in the new zone, and everything is reloaded: days and weeks regroup, and the whole
    /// fitness history is rebuilt (once).
    ///
    /// - Returns: Whether the profile was saved.
    public func setTimeZone(_ timeZone: TimeZone, asOf today: Date = .now) async -> Bool {
        let saved = await applyAthleteChange(asOf: today) { $0.timeZone = timeZone }
        if saved { await realignAfterCalendarChange(asOf: today) }
        return saved
    }

    /// Runs `change` on the current profile through `TrainingModel.updateAthlete`.
    private func applyAthleteChange(
        asOf today: Date, _ change: @escaping @Sendable (AthleteProfile) -> AthleteProfile
    ) async -> Bool {
        do {
            try await model.updateAthlete(asOf: today, change)
            return true
        } catch {
            return false
        }
    }

    /// `applyAthleteChange` for a change made in place.
    private func applyAthleteChange(
        asOf today: Date, _ change: @escaping @Sendable (inout AthleteProfile) -> Void
    ) async -> Bool {
        await applyAthleteChange(asOf: today) { athlete in
            var athlete = athlete
            change(&athlete)
            return athlete
        }
    }

    /// Keeps the displayed week on the day it showed, under a changed time zone or week start, then
    /// loads around it.
    private func realignAfterCalendarChange(asOf today: Date) async {
        goToPeriod(containing: displayedPeriodStart)
        await load(asOf: today)
    }
}
