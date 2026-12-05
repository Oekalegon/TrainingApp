import Foundation
import TrainingCore

/// How the Mac calendar writes a workout's or a week's figures (MAC-101).
enum MonthCalendarFormat {
    /// "45 min · 8 km". Figures that are missing or zero are left out; "–" without any.
    static func figures(
        duration: TimeInterval?, distanceMeters: Double?,
        distanceSystem: DistanceSystem = .deviceDefault
    ) -> String {
        var parts: [String] = []
        if let duration, duration > 0 {
            parts.append(WorkoutSuggestionsViewModel.duration(duration))
        }
        if let distanceMeters, distanceMeters > 0 {
            parts.append(WorkoutBlockCard.distanceText(distanceMeters, in: distanceSystem))
        }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }

    /// "3h29 · 18 km", for a tooltip or spoken label of a sidebar row; empty without any figure.
    static func compactFigures(
        duration: TimeInterval, distanceMeters: Double,
        distanceSystem: DistanceSystem = .deviceDefault
    ) -> String {
        compactFigureParts(duration: duration, distanceMeters: distanceMeters, distanceSystem: distanceSystem)
            .joined(separator: " · ")
    }

    /// "3h29" and "18 km", for the lines at the end of a sidebar row; each only when there is something to say.
    static func compactFigureParts(
        duration: TimeInterval, distanceMeters: Double, distanceSystem: DistanceSystem = .deviceDefault
    ) -> [String] {
        var parts: [String] = []
        let minutes = Int((duration / 60).rounded())
        if minutes >= 60 {
            parts.append(String(format: "%dh%02d", minutes / 60, minutes % 60))
        } else if minutes > 0 {
            parts.append("\(minutes) min")
        }
        if distanceMeters > 0 {
            let units = distanceMeters / RaceGoalText.metersPerUnit(distanceSystem)
            parts.append("\(Int(units.rounded())) \(RaceGoalText.distanceUnit(distanceSystem))")
        }
        return parts
    }
}
