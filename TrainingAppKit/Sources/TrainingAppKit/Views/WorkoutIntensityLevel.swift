import SwiftUI
import TrainingCore

/// The three intensities a workout card's profile tells apart (IOS-101): low green, moderate yellow, high red, and
/// taller as it gets harder, so the levels differ without their colour too. Coarser than the five heart-rate zones and
/// the four ``TrainingCore/IntensityCategory`` cases, which map onto it.
enum WorkoutIntensityLevel: Int, CaseIterable, Comparable {
    case low, moderate, high

    init(_ category: IntensityCategory) {
        switch category {
        case .veryLow, .low: self = .low
        case .medium: self = .moderate
        case .high: self = .high
        }
    }

    init(_ zone: HeartRateZone) {
        switch zone {
        case .recovery, .aerobic: self = .low
        case .tempo: self = .moderate
        case .threshold, .anaerobic: self = .high
        }
    }

    var color: Color {
        switch self {
        case .low: .green
        case .moderate: .yellow
        case .high: .red
        }
    }

    /// The height of this level's bar, as a part of the profile's height.
    var barHeight: Double {
        switch self {
        case .low: 0.4
        case .moderate: 2.0 / 3.0
        case .high: 1
        }
    }

    /// The level in words, for VoiceOver.
    var spokenName: String {
        switch self {
        case .low: "low"
        case .moderate: "moderate"
        case .high: "high"
        }
    }

    /// How opaque a profile's bars are, above their strip, for a done workout: faint, as the card's figures stand over
    /// them (IOS-106).
    static let doneOpacity = 0.15
    /// For a workout still to do: fainter, as it hasn't happened.
    static let plannedOpacity = 0.09

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}
