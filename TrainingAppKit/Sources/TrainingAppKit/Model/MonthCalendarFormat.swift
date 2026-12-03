import Foundation
import TrainingCore

/// How the Mac calendar writes a workout's or a week's figures (MAC-101).
enum MonthCalendarFormat {
    /// "45 min · 8 km", with a "~" before forecast figures (MVP2-8). Figures that are missing or zero
    /// are left out; "–" without any.
    static func figures(
        duration: TimeInterval?, distanceMeters: Double?, isEstimated: Bool,
        distanceSystem: DistanceSystem = .deviceDefault
    ) -> String {
        var parts: [String] = []
        if let duration, duration > 0 {
            parts.append(WorkoutSuggestionsViewModel.duration(duration))
        }
        if let distanceMeters, distanceMeters > 0 {
            parts.append(WorkoutBlockCard.distanceText(distanceMeters, in: distanceSystem))
        }
        guard !parts.isEmpty else { return "–" }
        return (isEstimated ? "~" : "") + parts.joined(separator: " · ")
    }
}
