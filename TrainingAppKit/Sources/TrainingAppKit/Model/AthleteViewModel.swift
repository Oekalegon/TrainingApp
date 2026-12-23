import Foundation
import TrainingCore

/// Drives the read-only athlete screens (design doc §2.3), the More tab's list and the screens it
/// opens (MVP2-123): everything here comes straight from `AthleteProfile`. Edits don't go through this
/// view model; they're `MicroCycleViewModel`'s (`MicroCycleViewModel+AthleteEditing`, MVP2-132).
///
/// Immutable after creation, like `ActivityDetailViewModel` — a plain struct, not an `@Observable`
/// class.
public struct AthleteViewModel {
    public let athlete: AthleteProfile

    public init(athlete: AthleteProfile) {
        self.athlete = athlete
    }

    /// The name to display, falling back to a generic label when the athlete hasn't set one yet
    /// (e.g. before the first HealthKit import pre-fills it).
    public var displayName: String {
        athlete.name.isEmpty ? "Athlete" : athlete.name
    }

    /// A one- or two-letter monogram derived from ``displayName`` — the avatar shown until the
    /// athlete chooses a photo (design doc §2.3).
    public var initials: String {
        let words = displayName.split(separator: " ")
        let letters = words.prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    /// When the athlete can run (MVP5-105), the athlete-level setting every new plan starts from.
    public var runAvailability: RunAvailability {
        athlete.runAvailability
    }

    /// The weekdays in the order the Running Availability section of the Calendar screen lists them: the athlete's week
    /// start first (`AthleteProfile.weekStartsOn`, which follows the device locale until changed).
    var runAvailabilityWeekdays: [Weekday] {
        athlete.weekStartsOn.weekOrder
    }

    private static let centimetersPerInch = 2.54

    /// The height as the screen writes it: "181 cm", or feet and inches ("5′11″") for miles; `nil` without one (IOS-154).
    func heightText(in system: DistanceSystem) -> String? {
        guard let centimeters = athlete.heightCentimeters else { return nil }
        switch system {
        case .metric:
            return "\(centimeters.formatted(.number.precision(.fractionLength(0...1)))) cm"
        case .imperial:
            let inches = Int((centimeters / Self.centimetersPerInch).rounded())
            return "\(inches / 12)′\(inches % 12)″"
        }
    }

    /// What the height field starts with: the height in centimetres, or in inches for miles; empty without one.
    func heightFieldText(in system: DistanceSystem) -> String {
        guard let centimeters = athlete.heightCentimeters else { return "" }
        let value = system == .metric ? centimeters : centimeters / Self.centimetersPerInch
        return value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))
    }

    /// What a typed height means (IOS-154).
    enum HeightEntry: Equatable {
        /// An empty field: the athlete means to remove the height.
        case remove
        /// A height in centimetres.
        case set(Double)
        /// A text that is no height: the stored one stays and the screen says so.
        case invalid
    }

    /// The heights the field takes, as the profile does, written in the unit `system` types: "50 to 275"
    /// centimetres, or "20 to 108" inches.
    static func heightRangeText(in system: DistanceSystem) -> String {
        let unit = system == .metric ? 1.0 : centimetersPerInch
        let low = Int((AthleteProfile.shortestHeightCentimeters / unit).rounded())
        let high = Int((AthleteProfile.tallestHeightCentimeters / unit).rounded())
        return "\(low) to \(high)"
    }

    /// What `text` means, read as centimetres, or as inches for miles. Only an empty text removes the height; one that
    /// can't be read, or that is outside the profile's range of heights (`AthleteProfile.shortestHeightCentimeters` to
    /// `tallestHeightCentimeters`), is invalid, so a typing slip doesn't
    /// delete the height on record.
    static func heightEntry(from text: String, in system: DistanceSystem) -> HeightEntry {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return .remove }
        guard let value = try? Double(trimmed, format: .number), value > 0 else { return .invalid }
        let centimeters = system == .metric ? value : value * centimetersPerInch
        let range = AthleteProfile.shortestHeightCentimeters...AthleteProfile.tallestHeightCentimeters
        return range.contains(centimeters) ? .set(centimeters) : .invalid
    }

    /// The athlete's picture as encoded image data, if they chose one (MVP2-132); the avatar shows the
    /// monogram otherwise.
    public var avatarImageData: Data? {
        athlete.avatarImageData
    }

    /// The heart-rate settings that choosing `method` on the Heart Rate Zones screen would record, from
    /// `today`: the current settings with only the zone method changed (MVP2-132). `nil` when there are
    /// no settings yet.
    ///
    /// When the method is lactate threshold and no lactate threshold is on record, the draft carries a
    /// default one and ``HeartRateSettingsDraft/needsLactateThresholdReview`` is `true`, so the screen
    /// opens the sheet to enter it rather than saving a threshold the athlete never gave.
    ///
    /// - Parameters:
    ///   - method: The method chosen.
    ///   - today: The day the change takes effect; injected for tests.
    func zoneMethodDraft(_ method: HeartRateZoneMethod, asOf today: Date = .now) -> HeartRateSettingsDraft? {
        guard let current = currentHeartRateZoneSettings else { return nil }
        var draft = HeartRateSettingsDraft(prefilling: current, effectiveDate: today)
        draft.zoneMethod = method
        if method == .lactateThreshold, draft.lactateThresholdHeartRate == nil {
            draft.lactateThresholdHeartRate = min(draft.maxHeartRate - 10, 170)
            draft.needsLactateThresholdReview = true
        }
        return draft
    }

    /// The athlete's age for the Personal Information screen (MVP2-124), in whole years as of `today`
    /// in the athlete's time zone, or `nil` while no date of birth is on record.
    ///
    /// - Parameter today: The date to compute the age as of; injected for tests.
    public func ageText(asOf today: Date = .now) -> String? {
        athlete.age(asOf: today).map { "\($0)" }
    }

    /// The zone settings currently in effect, if the athlete has any on record — MVP 1 shows only
    /// this, not the full `heartRateZoneHistory` timeline.
    public var currentHeartRateZoneSettings: HeartRateZoneSettings? {
        athlete.currentHeartRateZoneSettings
    }

    /// Where the current max heart rate came from, for a caption under the Maximum Heart Rate row (MVP2-56):
    /// "Estimated from age", "Measured in a workout on 24 Sep 2026", "Measured in a field test on …" or
    /// "Lab test on …" (MVP2-158). `nil` when there are no settings on record.
    ///
    /// A workout's or field test's date is the earliest entry carrying that source, which is the entry
    /// that starts at the workout itself; later entries raised to the same value share its source. A lab
    /// test's date is the one the athlete gave, not the day the settings take effect.
    public var maxHeartRateSourceDescription: String? {
        guard let settings = currentHeartRateZoneSettings else { return nil }
        switch settings.maxHeartRateSource {
        case .formula:
            return "Estimated from age"
        case .manual:
            return "Set by you on \(dateText(settings.effectiveDate))"
        case .workout:
            let measuredFrom = athlete.heartRateZoneHistory
                .filter { $0.maxHeartRateSource == settings.maxHeartRateSource }
                .map(\.effectiveDate)
                .min() ?? settings.effectiveDate
            return "Measured in a workout on \(dateText(measuredFrom))"
        case .fieldTest:
            let measuredFrom = athlete.heartRateZoneHistory
                .filter { $0.maxHeartRateSource == settings.maxHeartRateSource }
                .map(\.effectiveDate)
                .min() ?? settings.effectiveDate
            return "Measured in a field test on \(dateText(measuredFrom))"
        case .labTest(let measuredOn):
            return "Lab test on \(dateText(measuredOn))"
        }
    }

    /// Where the current lactate threshold heart rate came from, for a caption under the Lactate
    /// Threshold row (MVP2-158): "Set by you", "Measured in a field test on …" or "Lab test on …". `nil`
    /// when there is none on record.
    public var lactateThresholdSourceDescription: String? {
        guard let settings = currentHeartRateZoneSettings, settings.lactateThresholdHeartRateBPM != nil else {
            return nil
        }
        switch settings.lactateThresholdSource {
        case .manual:
            return "Set by you"
        case .fieldTest:
            let measuredFrom = athlete.heartRateZoneHistory
                .filter { $0.lactateThresholdSource == settings.lactateThresholdSource }
                .map(\.effectiveDate)
                .min() ?? settings.effectiveDate
            return "Measured in a field test on \(dateText(measuredFrom))"
        case .labTest(let measuredOn):
            return "Lab test on \(dateText(measuredOn))"
        }
    }

    /// `date` as "24 Sep 2026" in the athlete's time zone.
    private func dateText(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: athlete.timeZone).day().month(.abbreviated).year())
    }

    /// Every named zone's bpm range under ``currentHeartRateZoneSettings``, in zone order
    /// (1 through 5) — empty when there are no settings on record yet, or when the current
    /// method can't resolve a zone at all (`.lactateThreshold` with no LTHR set, matching
    /// `HeartRateZoneModel.zoneBPMRange(_:)`'s own `nil` cases).
    public var heartRateZoneRanges: [HeartRateZoneRange] {
        guard let settings = currentHeartRateZoneSettings else { return [] }
        let model = HeartRateZoneModel(settings: settings)
        return HeartRateZone.allCases.compactMap { zone in
            guard let bpmRange = model.zoneBPMRange(zone.rawValue) else { return nil }
            return HeartRateZoneRange(zone: zone, bpmRange: bpmRange)
        }
    }

    /// The date to offer when the athlete edits a history entry dated `entryDate`: the entry's own,
    /// except for one effective since the beginning of time (a profile stored before the history was
    /// dated), which has no date worth showing, so editing it records a new entry from `today`.
    ///
    /// - Parameters:
    ///   - entryDate: The entry's effective date.
    ///   - today: The date to use instead; injected for tests.
    public static func editingDate(for entryDate: Date, asOf today: Date = .now) -> Date {
        entryDate == .distantPast ? today : entryDate
    }

    /// Every heart-rate settings entry, newest first, for the history list (MVP2-132).
    public var heartRateHistory: [HeartRateZoneSettings] {
        athlete.heartRateZoneHistory.sorted { $0.effectiveDate > $1.effectiveDate }
    }

    /// Every pace entry, newest first, for the history list (MVP2-132).
    public var paceHistory: [PaceSettings] {
        athlete.paceHistory.sorted { $0.effectiveDate > $1.effectiveDate }
    }

    /// Every threshold power entry (IOS-180), newest first, for the history list: by sport, then power source, then date.
    public var powerThresholdHistory: [PowerThresholdSettings] {
        athlete.powerThresholdHistory.sorted {
            ($0.sport.displayName, $0.powerSource.displayName, $1.effectiveDate)
                < ($1.sport.displayName, $1.powerSource.displayName, $0.effectiveDate)
        }
    }

    /// The Tanaka estimate of maximum heart rate for the athlete's age on `today`, if a date of birth
    /// is on record.
    ///
    /// - Parameter today: The date to estimate as of; injected for tests.
    public func ageEstimatedMaxHeartRate(asOf today: Date = .now) -> Double? {
        athlete.dateOfBirth.map { TanakaHRMaxEstimator().estimatedMaxHeartRateBPM(dateOfBirth: $0, asOf: today) }
    }

    /// The age estimate to offer the athlete as a new maximum heart rate (MVP2-132), or `nil` when
    /// there's nothing to offer: it's never applied on its own, so the athlete decides.
    ///
    /// Offered only while the current maximum is itself an estimate (nothing more reliable than a formula
    /// would be replaced, see ``MaxHeartRateSource/isReplaceable(by:asOf:)``) and the new one differs by at
    /// least ``AthleteProfile/heartRateChangeToleranceBPM``; a maximum the athlete entered, a
    /// workout or test measured, or a lab test gave isn't compared with a formula.
    ///
    /// - Parameter today: The date to estimate as of; injected for tests.
    public func offeredMaxHeartRateEstimate(asOf today: Date = .now) -> Double? {
        guard let current = currentHeartRateZoneSettings,
              current.maxHeartRateSource.isReplaceable(by: .formula, asOf: today),
              let estimate = ageEstimatedMaxHeartRate(asOf: today),
              abs(estimate - current.maxHeartRateBPM) >= AthleteProfile.heartRateChangeToleranceBPM
        else { return nil }
        return estimate.rounded()
    }

    /// Threshold pace as minutes:seconds per kilometer, e.g. "4:00 /km".
    public var thresholdPaceText: String {
        Self.paceText(athlete.paceModel.thresholdPaceSecondsPerKilometer)
    }

    /// The date shown for an entry stored before its history existed.
    static let sinceTheStart = "Since the start"

    /// Whether `entry` is the only threshold of its sport and power source, so deleting it leaves those
    /// activities without power zones.
    func isOnlyPowerThreshold(_ entry: PowerThresholdSettings) -> Bool {
        !powerThresholdHistory.contains { $0 != entry && $0.sport == entry.sport && $0.powerSource == entry.powerSource }
    }

    /// What is said before a history entry of a zone screen is deleted (APP-81).
    ///
    /// - Parameters:
    ///   - value: The entry's figures, as its row shows them.
    ///   - date: The day it took effect, or ``sinceTheStart``.
    ///   - isLast: Whether no other entry is left to take its place.
    static func deleteMessage(of value: String, from date: String, isLast: Bool = false) -> String {
        let when = date == sinceTheStart ? "since the start" : "from \(date)"
        let after = isLast
            ? "Activities it applied to are no longer shown in zones."
            : "Activities it applied to use your other entries instead."
        return "\(value), \(when), is removed. \(after) This can't be undone."
    }

    /// `secondsPerKilometer` as minutes:seconds per kilometer, e.g. "4:00 /km".
    ///
    /// - Parameter secondsPerKilometer: The pace to format.
    public static func paceText(_ secondsPerKilometer: Double) -> String {
        let totalSeconds = Int(secondsPerKilometer.rounded())
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d /km", minutes, seconds)
    }
}
