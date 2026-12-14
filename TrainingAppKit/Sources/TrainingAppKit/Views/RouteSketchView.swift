import GeoCore
import SwiftUI
import Tracks

/// A route's line on the background alone (IOS-118), drawn as ``RouteOverlay`` draws it on a map: orange with a thin
/// white edge, a green start and a red end. The activity screen shows it where the route's map blocks aren't on the
/// phone; it never downloads them or asks to.
struct RouteSketchView: View {
    let route: Route
    var topInset: Double = 0
    var bottomInset: Double = 0
    var marker: Coordinate? = nil
    /// A stretch of the route marked over it (MAC-112); empty marks none.
    var highlight: [Coordinate] = []

    private static let line = AppAccent.color
    private static let start = Color(red: 0x2E / 255, green: 0xA4 / 255, blue: 0x4F / 255)
    private static let end = Color(red: 0xD7 / 255, green: 0x3A / 255, blue: 0x49 / 255)

    var body: some View {
        Canvas { context, size in
            let lines = RouteSketch.lines(of: route, in: size, topInset: topInset, bottomInset: bottomInset)
            var path = Path()
            for line in lines {
                path.addLines(line)
            }
            let round = StrokeStyle(lineWidth: AppAccent.lineWidth, lineCap: .round, lineJoin: .round)
            // The same line and edge as on a map, quieter than the kit's.
            context.stroke(
                path, with: .color(.white),
                style: StrokeStyle(lineWidth: AppAccent.lineWidth + 1.5, lineCap: .round, lineJoin: .round))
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
            if highlight.count > 1 {
                GeometryReader { geometry in
                    RouteHighlightLine(points: highlight.compactMap { coordinate in
                        RouteSketch.point(
                            for: coordinate, on: route, in: geometry.size, topInset: topInset, bottomInset: bottomInset)
                    })
                }
            }
        }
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
