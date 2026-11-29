import Foundation
import GeoCore
import MapDownload
import MapRender

/// The area the athlete frames on the Map tab to download a map for (MVP4-102): what is inside a frame on the map view, as it is
/// panned and zoomed. Worked out from the view's position and zoom, so the choice is tested without a screen.
struct AreaSelection: Equatable {
    /// The area inside the frame. With the map turned, the smallest north-up box that holds the whole frame.
    let box: BoundingBox

    /// The frame on a map view: room at the top for the buttons, and at the bottom for the panel that says what is selected.
    static func frame(in size: CGSize) -> CGRect {
        let side = 24.0, top = 90.0, bottom = 230.0
        return CGRect(x: side, y: top, width: max(size.width - 2 * side, 0), height: max(size.height - top - bottom, 0))
    }

    /// - Parameters:
    ///   - center: The coordinate in the middle of the map view.
    ///   - zoom: The map's zoom.
    ///   - bearing: The map's turn in degrees.
    ///   - viewSize: The size of the map view in points.
    ///   - frame: The frame in the view's coordinates.
    /// - Returns: `nil` for a frame without size, and for one that reaches a pole or the antimeridian, where a box can't be made.
    init?(center: Coordinate, zoom: Double, bearing: Double, viewSize: CGSize, frame: CGRect) {
        guard frame.width > 0, frame.height > 0 else { return nil }
        let viewport = MapViewport(center: center, zoom: zoom, width: viewSize.width, height: viewSize.height, bearing: bearing)
        let corners = [
            ScreenPoint(x: frame.minX, y: frame.minY), ScreenPoint(x: frame.maxX, y: frame.minY),
            ScreenPoint(x: frame.minX, y: frame.maxY), ScreenPoint(x: frame.maxX, y: frame.maxY),
        ].map(viewport.coordinate(at:))
        let box = BoundingBox(
            south: corners.map(\.latitude).min() ?? 0, west: corners.map(\.longitude).min() ?? 0,
            north: corners.map(\.latitude).max() ?? 0, east: corners.map(\.longitude).max() ?? 0)
        guard box.isValid, box.west >= -180, box.east <= 180 else { return nil }
        self.box = box
    }

    /// The middle of the selection, for naming it.
    var center: Coordinate { WebMercator.center(of: box) }

    /// The selection as an area to download, with a name.
    func area(named name: String) -> MapArea { MapArea(name: name, box: box) }

    /// Whether the area is small enough to build on the phone.
    var fitsPhone: Bool { area(named: "").fitsPhone }

    /// "12 × 9 km": the width and the height of the selection.
    var sizeText: String {
        let sides = area(named: "").sideKilometres
        return "\(Self.format(sides.westEast)) × \(Self.format(sides.northSouth)) km"
    }

    private static func format(_ kilometres: Double) -> String {
        kilometres < 10 ? String(format: "%.1f", kilometres) : String(Int(kilometres.rounded()))
    }
}
