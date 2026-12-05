import SwiftUI

/// The layout and formatters shared by the timeline's `ActivityCard`, `PlannedActivityCard` and `RaceCard` (design
/// doc §2.1, MVP1-41/MVP2-37), so their lines are laid out alike. Their shape and surfaces are ``CardStyle``.
enum TimelineCardStyle {
    /// Fixed so the icon's actual glyph width (which varies per sport) doesn't change where the
    /// second line's indent lands — the second line aligns to this width plus `iconSpacing`, not to
    /// the icon's own measured size.
    static let iconWidth: CGFloat = 22
    static let iconSpacing: CGFloat = 8
    /// Width reserved for the intensity marker (MVP2-51) — a small coloured circle leading the
    /// headline row, vertically aligned with the sport icon/name rather than spanning the card's
    /// full height. Reserved unconditionally, whether or not a given card has an intensity to show,
    /// so the sport icon lands at the same x on every card.
    static let intensityMarkerWidth: CGFloat = 16
    /// Where the second line (and, on `ActivityCard`, the linked plan's expected values) indents to
    /// — past the intensity marker slot and the sport icon, not tied to either's actual glyph size.
    static let secondLineIndent: CGFloat = intensityMarkerWidth + iconSpacing + iconWidth + iconSpacing

    /// The gap between the duration, distance and climb on a card's second line: extra spacing
    /// rather than a separator character.
    static let partSpacing = "   "

    static let loadFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
    static let measurementFormat = Measurement<UnitLength>.FormatStyle.measurement(width: .abbreviated)

    /// "1:30:00" — a duration as H:MM:SS, as both cards show it.
    static func durationText(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond))
    }

    /// "8 km" — a distance in the user's units, abbreviated, as both cards show it.
    static func distanceText(meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters).formatted(measurementFormat)
    }

    /// A card's second line: the duration and then the distance, each in its ``WorkoutColors`` colour. A missed
    /// workout's are left in the line's own colour, as nothing was done. `nil` with neither.
    static func extentText(duration: String?, distance: String?, isColored: Bool) -> Text? {
        let duration = duration.map { isColored ? Text($0).foregroundStyle(WorkoutColors.duration) : Text($0) }
        let distance = distance.map { isColored ? Text($0).foregroundStyle(WorkoutColors.distance) : Text($0) }
        switch (duration, distance) {
        case (let duration?, let distance?):
            return Text("\(duration)\(partSpacing)\(distance)")
        case (let duration?, nil):
            return duration
        case (nil, let distance?):
            return distance
        case (nil, nil):
            return nil
        }
    }

    /// "1 hour, 30 minutes" — for VoiceOver.
    static func spokenDuration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .wide))
    }

    /// "8 kilometers" — for VoiceOver.
    static func spokenDistance(meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters).formatted(.measurement(width: .wide))
    }
}
