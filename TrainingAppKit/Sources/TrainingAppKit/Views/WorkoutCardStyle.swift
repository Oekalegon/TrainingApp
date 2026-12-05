import SwiftUI

/// The layout and formatters shared by the day list's `ActivityCard`, `PlannedActivityCard` and `RaceCard` (design
/// doc §2.1, MVP1-41/MVP2-37), so their lines are laid out alike. Their shape and surfaces are ``CardStyle``.
enum WorkoutCardStyle {
    /// Between the ``SportBadge`` and the name beside it.
    static let iconSpacing: CGFloat = 10
    /// Where the lines under the name indent to: past the badge. ``WorkoutFigures`` gives it up when it needs
    /// the room.
    static let secondLineIndent: CGFloat = SportBadge.size + iconSpacing

    /// The workout's or race's name: body size, the largest text on a card.
    static let titleFont = Font.body.bold()
    /// The lesser parts of a card: the time of day, the Watch mark and why a workout can't go on the Watch.
    static let detailFont = Font.subheadline

    /// How far the second line moves up, toward the name: the badge is taller than the name beside it, which would
    /// otherwise leave the two lines of one workout apart.
    static let secondLineLift: CGFloat = 2

    /// The gap between the columns of ``WorkoutFigures``.
    static let figureSpacing: CGFloat = 12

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

    /// "1,240 m" — a climb, always in whole meters whatever the distance units, as a distance's rounding to
    /// kilometers would hide most of it.
    static func ascentText(meters: Double, locale: Locale = .current) -> String {
        Measurement(value: meters, unit: UnitLength.meters).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
                .locale(locale)
        )
    }

    /// "1,240 meters" — for VoiceOver.
    static func spokenAscent(meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters).formatted(
            .measurement(width: .wide, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0)))
        )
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
