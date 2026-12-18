import Foundation
import TrainingCore

/// The values of the threshold power sheet (IOS-180): a sport, a power source, the day it takes effect and the watts.
struct PowerThresholdDraft: Equatable {
    /// The sports with power zones, in the order the sheet offers them.
    static let sports: [Sport] = [.running, .cycling]
    /// The range of thresholds the sheet accepts, in watts.
    static let validWatts = 50...700

    var sport: Sport
    var powerSource: PowerSource
    var effectiveDate: Date
    var watts: Int

    /// A new entry for `sport` and `powerSource`, starting from the threshold in effect today, or a typical one.
    ///
    /// - Parameters:
    ///   - sport: The sport, running or cycling.
    ///   - powerSource: The kind of device.
    ///   - athlete: Supplies the threshold in effect on `effectiveDate`, to start from.
    ///   - effectiveDate: The day the entry takes effect.
    init(sport: Sport = .running, powerSource: PowerSource? = nil, athlete: AthleteProfile, effectiveDate: Date) {
        let powerSource = powerSource ?? .assumed(for: sport)
        self.sport = sport
        self.powerSource = powerSource
        self.effectiveDate = effectiveDate
        watts = Int(
            athlete.powerThreshold(for: sport, source: powerSource, asOf: effectiveDate)?.thresholdWatts
                ?? (sport == .cycling ? 200 : 250))
    }

    /// An existing entry, to change it.
    init(editing entry: PowerThresholdSettings, effectiveDate: Date) {
        sport = entry.sport
        powerSource = entry.powerSource
        self.effectiveDate = effectiveDate
        watts = Int(entry.thresholdWatts.rounded())
    }

    /// Changes the sport. The source follows it while it is still the one assumed for the old sport, so a ride's
    /// threshold isn't saved against the Watch by leaving the source alone.
    mutating func select(sport newSport: Sport) {
        if powerSource == .assumed(for: sport) { powerSource = .assumed(for: newSport) }
        sport = newSport
    }

    /// The entry to record, typed in by the athlete.
    var settings: PowerThresholdSettings {
        PowerThresholdSettings(
            effectiveDate: effectiveDate, sport: sport, powerSource: powerSource, thresholdWatts: Double(watts), source: .manual)
    }

    /// Why the threshold can't be saved, or `nil` when it can.
    var validationMessage: String? {
        Self.validWatts.contains(watts) ? nil : "Threshold power should be between \(Self.validWatts.lowerBound) and \(Self.validWatts.upperBound) W."
    }
}

extension PowerSource {
    /// The source a sport's power counts as while an activity's isn't read yet, and the one the threshold sheet starts
    /// on: a ride's power comes from a meter, a run's was read from the Watch (IOS-184).
    static func assumed(for sport: Sport) -> PowerSource {
        sport == .cycling ? .powerMeter : .unrecordedDefault
    }

    /// The name shown to the athlete.
    var displayName: String {
        switch self {
        case .appleWatch: "Apple Watch"
        case .stryd: "Stryd"
        case .powerMeter: "Power Meter"
        }
    }
}

extension ThresholdPowerSource {
    /// How the value was found, as a short label.
    var displayName: String {
        switch self {
        case .estimate: "Estimate"
        case .manual: "Typed in"
        case .test: "Test"
        }
    }
}
