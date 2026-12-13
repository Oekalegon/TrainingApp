import Charts
import GeoCore
import Observation
import SwiftUI
import Tracks

/// The stretch picked in a tab of the Mac's workout info panel (MAC-112): a step, a climb or descent, a split or a best
/// effort. The map and the elevation profile above the tabs mark it too.
@Observable
@MainActor
final class WorkoutPanelHighlight {
    /// Seconds since the start for a done workout, metres along the course for a plan; `nil` when nothing is picked.
    var span: ClosedRange<Double>?
    /// The moment under the pointer in a tab's chart, in the same measure as ``span``; `nil` when the pointer is on none.
    var hovered: Double?
}

extension EnvironmentValues {
    /// The info panel's highlight, for the tabs to report what is picked in them; `nil` outside the panel.
    @Entry var workoutPanelHighlight: WorkoutPanelHighlight?
}

extension View {
    /// Tells the info panel what is picked here (MAC-112); nothing outside the panel. Leaving the tab takes it away.
    func reportsPanelHighlight(_ span: ClosedRange<Double>?) -> some View {
        modifier(ReportsPanelHighlight(span: span))
    }
}

extension View {
    /// Tells the info panel which moment the pointer is on in a chart here (MAC-112), so the map and the profile show it
    /// too; nothing outside the panel.
    func reportsPanelHover(_ value: Double?) -> some View {
        modifier(ReportsPanelHover(value: value))
    }
}

private struct ReportsPanelHover: ViewModifier {
    let value: Double?
    @Environment(\.workoutPanelHighlight) private var highlight

    func body(content: Content) -> some View {
        content
            .onChange(of: value) { highlight?.hovered = value }
            .onDisappear { if value != nil { highlight?.hovered = nil } }
    }
}

/// The line at the moment the pointer is on, in the panel's elevation profile (MAC-112).
struct PanelHoverMark: ChartContent {
    let value: Double?

    var body: some ChartContent {
        if let value {
            RuleMark(x: .value("Pointer", value))
                .foregroundStyle(Color.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1))
        }
    }
}

private struct ReportsPanelHighlight: ViewModifier {
    let span: ClosedRange<Double>?
    @Environment(\.workoutPanelHighlight) private var highlight

    func body(content: Content) -> some View {
        content
            .onChange(of: span, initial: true) { highlight?.span = span }
            .onDisappear { highlight?.span = nil }
    }
}

extension ActivityRoutePositions {
    /// The positions from `start` to `end`, the ends between the fixes either side; empty where the route says nothing.
    func coordinates(from start: Date, to end: Date) -> [Coordinate] {
        let inside = fixCoordinates(from: start, to: end)
        guard !inside.isEmpty else { return [] }
        return [coordinate(at: start)].compactMap { $0 } + inside + [coordinate(at: end)].compactMap { $0 }
    }
}

extension Route {
    /// The points from `start` to `end` metres along the route (a course's stretch, MAC-112).
    func coordinates(fromDistance start: Double, to end: Double) -> [Coordinate] {
        zip(points, distances).filter { (start...end).contains($0.1) }.map(\.0.coordinate)
    }
}
