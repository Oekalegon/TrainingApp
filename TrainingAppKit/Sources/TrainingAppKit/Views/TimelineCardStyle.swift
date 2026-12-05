import SwiftUI

/// The layout and formatters shared by the day list's `ActivityCard`, `PlannedActivityCard` and `RaceCard` (design
/// doc §2.1, MVP1-41/MVP2-37), so their lines are laid out alike. Their shape and surfaces are ``CardStyle``.
enum TimelineCardStyle {
    /// Between the ``SportBadge`` and the name beside it.
    static let iconSpacing: CGFloat = 10
    /// Where the second line (and, on `ActivityCard`, the linked plan's expected values) indents to: past the
    /// badge, so it starts under the name.
    static let secondLineIndent: CGFloat = SportBadge.size + iconSpacing

    /// The workout's or race's name, the largest text on a card.
    static let titleFont = Font.title2.bold()
    /// A card's duration and distance, the figures read first. A linked plan's expected ones take it too, so each
    /// stays under the value it compares with.
    static let figureFont = Font.title3.bold().monospacedDigit()
    /// The lesser parts of a card: the load, the climb, the time of day, the Watch mark and why a workout can't go on the Watch.
    static let detailFont = Font.subheadline
    /// How far a line of figures may shrink before it is cut off, on a narrow phone or at large text sizes.
    static let figureScale: CGFloat = 0.7

    /// How far the second line moves up, toward the name: the headline is as tall as the badge, which would
    /// otherwise leave the two lines of one workout apart.
    static let secondLineLift: CGFloat = 4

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

    /// A card's whole second line as one text: the figures large, then each detail there is (load, climb) in the
    /// smaller ``detailFont``. `nil` details are left out.
    static func figureLine(_ figures: Text?, details: [Text?]) -> Text {
        var parts = details.compactMap { $0?.font(detailFont) }
        if let figures { parts.insert(figures.font(figureFont), at: 0) }
        guard let first = parts.first else { return Text(verbatim: "") }
        return parts.dropFirst().reduce(first) { Text("\($0)\(partSpacing)\($1)") }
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
