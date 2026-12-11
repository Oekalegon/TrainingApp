import GeoCore
import SwiftUI
import Tracks

/// A route's line on the background alone (IOS-118), drawn as ``RouteOverlay`` draws it on a map: blue with a light
/// casing, a green start and a red end. The activity screen shows it where the route's map blocks aren't on the
/// phone; it never downloads them or asks to.
struct RouteSketchView: View {
    let route: Route
    var topInset: Double = 0
    var bottomInset: Double = 0
    var marker: Coordinate? = nil

    private static let line = Color(red: 0x2F / 255, green: 0x6F / 255, blue: 0xED / 255)
    private static let start = Color(red: 0x2E / 255, green: 0xA4 / 255, blue: 0x4F / 255)
    private static let end = Color(red: 0xD7 / 255, green: 0x3A / 255, blue: 0x49 / 255)

    var body: some View {
        Canvas { context, size in
            let lines = RouteSketch.lines(of: route, in: size, topInset: topInset, bottomInset: bottomInset)
            var path = Path()
            for line in lines {
                path.addLines(line)
            }
            let round = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
            context.stroke(path, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            context.stroke(path, with: .color(Self.line), style: round)
            if let first = lines.first?.first {
                dot(at: first, color: Self.start, in: &context)
            }
            if let last = lines.last?.last {
                dot(at: last, color: Self.end, in: &context)
            }
        }
        .accessibilityHidden(true)
        .overlay {
            if let marker {
                GeometryReader { geometry in
                    if let point = RouteSketch.point(
                        for: marker, on: route, in: geometry.size, topInset: topInset, bottomInset: bottomInset
                    ) {
                        RouteMarkerDot().position(point)
                    }
                }
            }
        }
    }

    private func dot(at point: CGPoint, color: Color, in context: inout GraphicsContext) {
        let circle = Path(ellipseIn: CGRect(x: point.x - 6, y: point.y - 6, width: 12, height: 12))
        context.fill(circle, with: .color(color))
        context.stroke(circle, with: .color(.white), lineWidth: 1.5)
    }
}
