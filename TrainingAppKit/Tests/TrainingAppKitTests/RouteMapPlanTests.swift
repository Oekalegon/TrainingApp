import CoreLocation
import Foundation
import GeoCore
import MapLibrary
import Testing
@testable import TrainingAppKit

@Suite("Route map plan and place names (MVP4-101)")
struct RouteMapPlanTests {
    private let size = CGSize(width: 400, height: 400)

    @Test("a route on the map is shown, a route off it is said to be outside, and a map that gives no area is tried")
    func plan() {
        let map = BoundingBox(south: 47.0, west: 9.4, north: 47.3, east: 9.7)
        let inside = BoundingBox(south: 47.1, west: 9.5, north: 47.12, east: 9.52)
        let partly = BoundingBox(south: 47.2, west: 9.6, north: 47.5, east: 9.9)
        let outside = BoundingBox(south: 52.0, west: 5.0, north: 52.1, east: 5.1)
        if case .show(let centre, let zoom) = RouteMapPlan.make(routeBounds: inside, mapBounds: map, viewSize: size) {
            #expect(abs(centre.longitude - 9.51) < 1e-9 && zoom > 10)
        } else { Issue.record("a route inside the map is shown") }
        if case .show = RouteMapPlan.make(routeBounds: partly, mapBounds: map, viewSize: size) {} else { Issue.record("a route partly on the map is shown") }
        #expect(RouteMapPlan.make(routeBounds: outside, mapBounds: map, viewSize: size) == .outsideMap)
        if case .show = RouteMapPlan.make(routeBounds: outside, mapBounds: nil, viewSize: size) {} else { Issue.record("an unknown area is tried") }
    }

    @Test("a place without a name is named by its coordinates")
    func fallbackName() {
        #expect(PlaceName.fallback(Coordinate(latitude: 52.0, longitude: 5.0)) == "52.00° N 5.00° E")
        #expect(PlaceName.fallback(Coordinate(latitude: -33.9, longitude: -70.7)) == "33.90° S 70.70° W")
    }
}

@Suite("Map tab plan and location access (MVP4-101)")
struct MapTabPlanTests {
    private let size = CGSize(width: 400, height: 800)
    private let map = BoundingBox(south: 47.0, west: 9.4, north: 47.3, east: 9.7)
    private let here = Coordinate(latitude: 47.1, longitude: 9.5)
    private let away = Coordinate(latitude: 52.0, longitude: 5.0)

    @Test("on opening, the map looks at the athlete when they are on it, else at the whole map, else stays")
    func opening() {
        #expect(MapTabPlan.viewOnOpening(position: here, mapBounds: map, viewSize: size)?.center == here)
        #expect(MapTabPlan.viewOnOpening(position: here, mapBounds: map, viewSize: size)?.zoom == MapTabPlan.positionZoom)
        let whole = MapTabPlan.viewOnOpening(position: away, mapBounds: map, viewSize: size)
        #expect(whole?.center == WebMercator.center(of: map))
        #expect((whole?.zoom ?? 99) < MapTabPlan.positionZoom)
        #expect(MapTabPlan.viewOnOpening(position: nil, mapBounds: map, viewSize: size)?.center == WebMercator.center(of: map))
        #expect(MapTabPlan.viewOnOpening(position: here, mapBounds: nil, viewSize: size)?.center == here)
        #expect(MapTabPlan.viewOnOpening(position: nil, mapBounds: nil, viewSize: size) == nil)
    }

    @Test("the first position moves the map only when it is on the map, and never zooms out")
    func firstFix() {
        #expect(MapTabPlan.viewOnFirstFix(found: here, mapBounds: map, zoom: 3)?.zoom == MapTabPlan.positionZoom)
        #expect(MapTabPlan.viewOnFirstFix(found: here, mapBounds: map, zoom: 17)?.zoom == 17)
        #expect(MapTabPlan.viewOnFirstFix(found: away, mapBounds: map, zoom: 3) == nil)
        #expect(MapTabPlan.viewOnFirstFix(found: away, mapBounds: nil, zoom: 3)?.center == away)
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
}
