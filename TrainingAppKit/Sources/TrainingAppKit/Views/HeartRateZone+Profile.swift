import SwiftUI
import TrainingCore

/// How a heart-rate zone is drawn on an intensity profile (IOS-106, IOS-173): in the zone's own colour (``HeartRateZone/color``,
/// blue to red as everywhere else in the app), and taller as it gets harder, so the zones differ without their colour too.
extension HeartRateZone {
    /// The height of this zone's bar, as a part of the profile's height.
    var barHeight: Double {
        switch self {
        case .recovery: 0.3
        case .aerobic: 0.45
        case .tempo: 0.6
        case .threshold: 0.8
        case .anaerobic: 1
        }
    }

    /// The zone in words, for VoiceOver, e.g. "zone 4".
    var spokenName: String { "zone \(rawValue)" }

    /// How opaque a profile's bars are, above their strip, for a done workout: faint, as the card's figures stand over
    /// them (IOS-106).
    static let doneProfileOpacity = 0.15
    /// For a workout still to do: fainter, as it hasn't happened.
    static let plannedProfileOpacity = 0.09
}
