import SwiftUI
#if os(macOS)
import AppKit
#endif

/// The colours of a workout's figures on the redesign's cards (IOS-101): the same for an activity and a planned
/// workout. The words and units beside them say what each is, so colour is never the only sign. The colours of the
/// intensity profile are ``WorkoutIntensityLevel/color``.
enum WorkoutColors {
    #if os(macOS)
    // The Mac follows the system's appearance: darker shades on a light window, the iPhone's on a dark one.
    static let duration = adaptive(light: (138, 99, 0), dark: (255, 214, 10))
    static let distance = adaptive(light: (0, 98, 184), dark: (100, 181, 255))
    static let climb = adaptive(light: (30, 110, 60), dark: (72, 176, 108))
    static let elevation = adaptive(light: (140, 82, 40), dark: (190, 132, 84))
    static let cadence = adaptive(light: (0, 125, 110), dark: (100, 214, 194))
    static let groundContact = cadence
    static let verticalOscillation = cadence
    static let stepLength = cadence
    static let verticalRatio = cadence
    static let shoes = adaptive(light: (130, 90, 50), dark: (205, 170, 125))
    static let effort = adaptive(light: (120, 80, 180), dark: (192, 164, 255))

    private static func adaptive(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: value.0 / 255, green: value.1 / 255, blue: value.2 / 255, alpha: 1)
        })
    }
    #else
    static let duration = Color.yellow
    /// A lighter blue than the system's, which is too dim for figures on a dark card.
    static let distance = Color(red: 100 / 255, green: 181 / 255, blue: 255 / 255)
    /// A dark green, apart from the brighter green of low intensity, yet readable on a dark card.
    static let climb = Color(red: 52 / 255, green: 148 / 255, blue: 84 / 255)
    /// Brown for the elevation on the activity screen (IOS-130): its chart and its figures in the details grid.
    static let elevation = Color(red: 190 / 255, green: 132 / 255, blue: 84 / 255)
    /// Teal for the cadence on the running dynamics card (IOS-132).
    static let cadence = Color(red: 100 / 255, green: 214 / 255, blue: 194 / 255)
    /// The other running dynamics share the cadence colour, so the card reads as one family.
    static let groundContact = cadence
    static let verticalOscillation = cadence
    static let stepLength = cadence
    static let verticalRatio = cadence
    /// A light brown for the pair of shoes (IOS-145).
    static let shoes = Color(red: 205 / 255, green: 170 / 255, blue: 125 / 255)
    /// A light purple for the relative effort.
    static let effort = Color(red: 192 / 255, green: 164 / 255, blue: 255 / 255)
    #endif
}

extension ActivityGradeZone {
    /// Warm going up and cool going down, so the two can't be mistaken; `nil` for gentle ground, which isn't coloured.
    var color: Color? {
        switch self {
        case .gentle: nil
        case .moderateClimb: .yellow
        case .steepClimb: .orange
        case .verySteepClimb: .red
        case .extremeClimb: .purple
        case .moderateDescent: Color(red: 120 / 255, green: 205 / 255, blue: 255 / 255)
        case .steepDescent: .blue
        case .verySteepDescent: .indigo
        case .extremeDescent: Color(red: 88 / 255, green: 44 / 255, blue: 150 / 255)
        }
    }
}
