import Foundation
import GeoCore
import MapLibrary
import Testing
@testable import TrainingAppKit

@Suite("Route map plan (MVP4-101)")
struct RouteMapPlanTests {
    private let size = CGSize(width: 400, height: 400)

    @Test("a route on the map is shown, a route off it is said to be outside, and a map that gives no area is tried")
    func plan() {
        let map = BoundingBox(south: 47.0, west: 9.4, north: 47.3, east: 9.7)
        let inside = BoundingBox(south: 47.1, west: 9.5, north: 47.12, east: 9.52)
        let partly = BoundingBox(south: 47.2, west: 9.6, north: 47.5, east: 9.9)
        let outside = BoundingBox(south: 52.0, west: 5.0, north: 52.1, east: 5.1)
        if case .show(let centre, let zoom) = RouteMapPlan.make(routeBounds: inside, mapBounds: [map], viewSize: size) {
            #expect(abs(centre.longitude - 9.51) < 1e-9 && zoom > 10)
        } else { Issue.record("a route inside the map is shown") }
        if case .show = RouteMapPlan.make(routeBounds: partly, mapBounds: [map], viewSize: size) {} else { Issue.record("a route partly on the map is shown") }
        #expect(RouteMapPlan.make(routeBounds: outside, mapBounds: [map], viewSize: size) == .outsideMaps)
        let other = BoundingBox(south: 51.9, west: 4.9, north: 52.2, east: 5.2)
        if case .show = RouteMapPlan.make(routeBounds: outside, mapBounds: [map, other], viewSize: size) {} else { Issue.record("any map counts") }
        if case .show = RouteMapPlan.make(routeBounds: outside, mapBounds: [], viewSize: size) {} else { Issue.record("an unknown area is tried") }
    }

    @Test("room kept at the bottom puts the route above it: the view looks further south and not closer (MVP4-109)")
    func insets() {
        let box = BoundingBox(south: 47.1, west: 9.5, north: 47.2, east: 9.52)
        guard case .show(let plain, let plainZoom) = RouteMapPlan.make(routeBounds: box, mapBounds: [], viewSize: size),
              case .show(let raised, let zoom) = RouteMapPlan.make(
                routeBounds: box, mapBounds: [], viewSize: size, bottomInset: 100)
        else {
            Issue.record("a route is shown")
            return
        }
        #expect(zoom < plainZoom && raised.latitude < plain.latitude && raised.longitude == plain.longitude)
        // The route's southern end is above the 100 points kept free.
        let world = WebMercator.tileSize * pow(2, zoom)
        let south = size.height / 2 + (WebMercator.y(latitude: box.south) - WebMercator.y(latitude: raised.latitude)) * world
        #expect(south < size.height - 100)
        // And it takes up the 85% of the 300 points left, not less.
        let north = size.height / 2 + (WebMercator.y(latitude: box.north) - WebMercator.y(latitude: raised.latitude)) * world
        #expect(abs((south - north) - 300 * RouteMapPlan.fill) < 1)
    }

    @Test("a very short route is not zoomed in on closer than a few streets (MVP4-109)")
    func short() {
        let steps = BoundingBox(south: 47.1, west: 9.5, north: 47.10001, east: 9.50001)
        if case .show(_, let zoom) = RouteMapPlan.make(routeBounds: steps, mapBounds: [], viewSize: size) {
            #expect(zoom == RouteMapPlan.closestZoom)
        } else { Issue.record("a short route is shown") }
    }
}

@Suite("Map tab plan and location access (MVP4-101)")
struct MapTabPlanTests {
    private let size = CGSize(width: 400, height: 800)
    private let map = BoundingBox(south: 47.0, west: 9.4, north: 47.3, east: 9.7)
    private let here = Coordinate(latitude: 47.1, longitude: 9.5)
    private let away = Coordinate(latitude: 52.0, longitude: 5.0)

    @Test("on opening, the map looks at the athlete, else at all the maps, else stays")
    func opening() {
        #expect(MapTabPlan.viewOnOpening(position: here, mapBounds: [map], viewSize: size)?.zoom == MapTabPlan.positionZoom)
        #expect(MapTabPlan.viewOnOpening(position: away, mapBounds: [map], viewSize: size)?.center == away)
        #expect(MapTabPlan.viewOnOpening(position: away, mapBounds: [map], viewSize: size)?.zoom == WorldOverview.positionZoom)
        #expect(MapTabPlan.viewOnOpening(position: nil, mapBounds: [map], viewSize: size)?.center == WebMercator.center(of: map))
        let other = BoundingBox(south: 51.9, west: 4.9, north: 52.2, east: 5.2)
        let both = MapTabPlan.viewOnOpening(position: nil, mapBounds: [map, other], viewSize: size)
        #expect(abs((both?.center.longitude ?? 0) - 7.3) < 0.01)
        #expect(MapTabPlan.viewOnOpening(position: nil, mapBounds: [], viewSize: size) == nil)
    }

    @Test("a found position is looked at closely on a map and as far as the overview draws elsewhere, and never zooms out")
    func found() {
        #expect(MapTabPlan.view(at: here, mapBounds: [map], zoom: 3).zoom == MapTabPlan.positionZoom)
        #expect(MapTabPlan.view(at: here, mapBounds: [map], zoom: 17).zoom == 17)
        #expect(MapTabPlan.view(at: away, mapBounds: [map], zoom: 3).zoom == WorldOverview.positionZoom)
        #expect(MapTabPlan.view(at: away, mapBounds: [], zoom: 3).center == away)
    }

    @Test("the system's authorization values become the three choices")
    func access() {
        #expect(LocationAccess(.notDetermined) == .undecided)
        #expect(LocationAccess(.denied) == .denied)
        #expect(LocationAccess(.restricted) == .denied)
        #if os(iOS)
        #expect(LocationAccess(.authorizedWhenInUse) == .allowed)
        #endif
        #expect(LocationAccess(.authorizedAlways) == .allowed)
    }

    @Test("what deleting says depends on the kind of map")
    func deleteMessages() {
        func item(_ kind: MapItem.Kind) -> MapItem { MapItem(id: "a", name: "a", kind: kind, bytes: nil, date: .now) }
        #expect(MapsView.deleteMessage(item(.file)).contains("copy"))
        #expect(MapsView.deleteMessage(item(.blocks)).contains("built on this phone"))
        #expect(MapsView.deleteMessage(item(.linkedFile)).contains("link"))
        #expect(!MapsView.deleteMessage(item(.linkedFile)).contains("built"))
    }

    @Test("a picked stretch fills the map closer in than the whole route, and too little of one is no view (MAC-112)")
    func focusOnStretch() throws {
        let focus = RouteMapFocus(size: CGSize(width: 400, height: 470), topInset: 8, bottomInset: 166)
        let whole = [Coordinate(latitude: 59.90, longitude: 10.60), Coordinate(latitude: 60.00, longitude: 10.80)]
        let stretch = [Coordinate(latitude: 59.95, longitude: 10.70), Coordinate(latitude: 59.96, longitude: 10.72)]
        let wholeView = try #require(focus.view(of: whole))
        let stretchView = try #require(focus.view(of: stretch))
        #expect(stretchView.zoom > wholeView.zoom)
        #expect(abs(stretchView.center.longitude - 10.71) < 0.001)
        // Room kept at the bottom for the profile: the view looks further south than the stretch's middle.
        #expect(stretchView.center.latitude < 59.955)
        #expect(focus.view(of: [stretch[0]]) == nil)
        #expect(RouteMapFocus(size: .zero, topInset: 0, bottomInset: 0).view(of: stretch) == nil)
    }
}
