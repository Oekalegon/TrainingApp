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

    /// The kit's route style with the orange line, and the orange outline on the waypoints.
    static var routeStyle: RouteOverlayStyle {
        var style = RouteOverlayStyle.standard
        style.line.color = MapColor(hex: hex)
        style.waypointOutline = MapColor(hex: hex)
        return style
    }
}
