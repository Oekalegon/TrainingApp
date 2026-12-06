import SwiftUI

/// The layout and formatters shared by the workouts list's ``WorkoutCard`` and `RaceCard` (design doc §2.1,
/// MVP1-41/MVP2-37), so their lines are laid out alike. Their shape and surfaces are ``CardStyle``.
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

    /// The height of the name's capitals and the room under its baseline, at the standard text size. They scale
    /// with the name.
    static let titleCapHeight: CGFloat = 12
    static let titleDescent: CGFloat = 4

    /// How far the badge, whose top is level with the name's, reaches below a name of one line. The title row of a
    /// ``WorkoutCard`` is only as tall as its name, so that the figures stand right under it, however many lines it
    /// takes; what starts under the badge moves down by this, also under a name of two lines, where it leaves a little
    /// more room than needed. Nothing once large text makes the name as tall as the badge.
    ///
    /// - Parameters:
    ///   - capHeight: ``titleCapHeight`` at the current text size.
    ///   - descent: ``titleDescent`` at the current text size.
    static func badgeOverhang(capHeight: CGFloat, descent: CGFloat) -> CGFloat {
        // The lines keep the card's own spacing of 2 points between them.
        max(0, SportBadge.size - capHeight - descent - 2)
    }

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
