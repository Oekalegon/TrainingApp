import MapLibrary
import SwiftUI
import TrainingCore

/// The map card of a planned workout or race with a course (IOS-157): the course over the athlete's maps, or its line
/// alone where there is no map of it yet, with its length. A picture, not a map to pan: tapping it opens the full map
/// (through `onSelect`).
public struct CourseMapCard: View {
    let map: RouteMapViewModel
    let distanceMeters: Double
    var system: DistanceSystem
    var onSelect: () -> Void

    /// - Parameters:
    ///   - map: The course's map (``RouteMapViewModel/courseMap(for:library:supply:)``).
    ///   - distanceMeters: The course's length.
    ///   - system: The athlete's distance unit.
    ///   - onSelect: Opens the full map.
    public init(
        map: RouteMapViewModel, distanceMeters: Double, system: DistanceSystem = .deviceDefault,
        onSelect: @escaping () -> Void
    ) {
        self.map = map
        self.distanceMeters = distanceMeters
        self.system = system
        self.onSelect = onSelect
    }

    public var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 8) {
                RouteMapView(
                    viewModel: map, topInset: 0, bottomInset: 0, showsCredit: true, sketchesWithoutMap: true,
                    showsLabels: false)
                    .frame(height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .allowsHitTesting(false)
                ActivityFigure.textWithSmallUnit(ActivityDistanceTrack.axisText(meters: distanceMeters, in: system))
                    .appFont(.headline).monospacedDigit()
                    .foregroundStyle(WorkoutColors.distance)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The label stands for the button's contents; the button keeps its trait.
        .accessibilityLabel("Map of the course")
        .accessibilityValue(ActivityDistanceTrack.axisText(meters: distanceMeters, in: system))
        .accessibilityHint("Shows the course on the full map")
    }
}

extension RouteMapViewModel {
    /// The map of `course`, or `nil` when it has fewer than two places to draw (IOS-157).
    ///
    /// - Parameters:
    ///   - course: The course.
    ///   - library: The athlete's maps.
    ///   - supply: Where a map the course lacks comes from: built here on the Mac, asked of the Mac on a paired iPhone,
    ///     else nowhere.
    static func courseMap(for course: Course, library: MapLibrary, supply: Supply) -> RouteMapViewModel? {
        CourseRouteLine.make(course).map { RouteMapViewModel(route: $0, library: library, supply: supply) }
    }
}
