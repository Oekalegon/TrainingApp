import MapStyle
import SwiftUI
import TrackOverlays

/// The orange of the app: its accent colour (`AccentColor` in the iOS asset catalog, the same value) and the line of a route on a map
/// (IOS-149), so that the track and the controls are one colour.
enum AppAccent {
    /// The orange as `0xRRGGBB`.
    static let hex: UInt32 = 0xFF8A00

    /// For SwiftUI drawing.
    static let color = Color(
        red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)

    /// The width of the route's line in points; the kit's own is 5.
    static let lineWidth = 4.0

    /// The kit's route style with the orange line, a thinner line and a quieter edge, and the orange outline on the waypoints.
    ///
    /// - Parameter onDark: `true` for the dark map, where the edge is dark: a white one is a bright ring on a dark map.
    static func routeStyle(onDark: Bool) -> RouteOverlayStyle {
        var style = RouteOverlayStyle.standard
        style.line.color = MapColor(hex: hex)
        style.line.width = lineWidth
        // An opaque edge, thin: the kit's renderer leaves a translucent edge's transparency on for the line drawn over it, which
        // would make the orange itself pale. A narrow edge is the quiet one.
        style.line.casing = .init(color: MapColor(hex: onDark ? 0x000000 : 0xFFFFFF), extraPoints: 0.75)
        style.waypointOutline = MapColor(hex: hex)
        return style
    }
}
