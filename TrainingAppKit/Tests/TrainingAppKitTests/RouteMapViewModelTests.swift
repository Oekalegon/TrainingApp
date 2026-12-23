import Foundation
import GeoCore
import MapLibrary
import Testing
import Tracks
@testable import TrainingAppKit

@MainActor
@Suite("RouteMapViewModel (MVP4-101)")
struct RouteMapViewModelTests {
    private let size = CGSize(width: 400, height: 400)

    @Test("without a map it says there is none")
    func noMap() throws {
        let (library, _) = try MapTestSupport.library()
        let model = RouteMapViewModel(route: try MapTestSupport.route(), library: library)
        if case .idle = model.state {} else { Issue.record("starts idle") }
        model.load(viewSize: size)
        if case .noMap = model.state {} else { Issue.record("no map") }
    }

    @Test("a route on a map is ready, centred on the route, and keeps its overlay when loaded again")
    func ready() throws {
        let (library, _) = try MapTestSupport.library()
        library.add([try MapTestSupport.storeFile(in: try MapTestSupport.folder())])
        let model = RouteMapViewModel(route: try MapTestSupport.route(), library: library)
        model.load(viewSize: size)
        guard case .ready(let first) = model.state else { Issue.record("ready"); return }
        #expect(first.maps.maps.map(\.id) == ["vaduz.gmk"])
        #expect(abs(first.center.longitude - model.route.boundingBox.west - (model.route.boundingBox.east - model.route.boundingBox.west) / 2) < 1e-9)
        #expect(first.zoom > 10 && first.zoom <= 17)
        // A new size changes where to look and how far to zoom; the map and the drawn overlay stay.
        model.load(viewSize: CGSize(width: 200, height: 200))
        guard case .ready(let second) = model.state else { Issue.record("ready again"); return }
        #expect(second.maps === first.maps && second.overlay === first.overlay)
        #expect(second.zoom < first.zoom)
    }

    @Test("a route off all the maps is said to be outside them")
    func outside() throws {
        let (library, _) = try MapTestSupport.library()
        library.add([try MapTestSupport.storeFile(in: try MapTestSupport.folder())])
        let amsterdam = try MapTestSupport.route(from: Coordinate(latitude: 52.37, longitude: 4.89))
        let model = RouteMapViewModel(route: amsterdam, library: library)
        model.load(viewSize: size)
        guard case .outsideMaps = model.state else { Issue.record("outside"); return }
    }

    @Test("all maps are opened, a map added later is taken in, and with none that opens it is reported")
    func allAndFail() throws {
        let (library, _) = try MapTestSupport.library()
        let source = try MapTestSupport.folder()
        library.add([try MapTestSupport.storeFile(named: "a.gmk", in: source)])
        let model = RouteMapViewModel(route: try MapTestSupport.route(), library: library)
        model.load(viewSize: size)
        library.add([try MapTestSupport.storeFile(named: "b.gmk", in: source)])
        model.load(viewSize: size)
        guard case .ready(let ready) = model.state else { Issue.record("ready"); return }
        #expect(Set(ready.maps.maps.map(\.id)) == ["a.gmk", "b.gmk"])
        // The files are damaged after they were added.
        for name in ["a.gmk", "b.gmk"] { try Data("damaged".utf8).write(to: library.mapsDirectory.appendingPathComponent(name)) }
        library.reload()
        model.load(viewSize: size)
        guard case .failed(let text) = model.state else { Issue.record("failed"); return }
        #expect(!text.isEmpty)
    }

    @Test("a map the athlete moved opens where it was when more maps arrive, and fits the route again at another size")
    func keepsWhereMoved() throws {
        let (library, _) = try MapTestSupport.library()
        let source = try MapTestSupport.folder()
        library.add([try MapTestSupport.storeFile(named: "a.gmk", in: source)])
        let model = RouteMapViewModel(route: try MapTestSupport.route(), library: library)
        model.load(viewSize: size)
        guard case .ready(let fitted) = model.state else { Issue.record("ready"); return }
        let moved = Coordinate(latitude: 47.2, longitude: 9.6)
        model.keep(center: moved, zoom: 12)

        library.add([try MapTestSupport.storeFile(named: "b.gmk", in: source)])
        model.load(viewSize: size)
        guard case .ready(let again) = model.state else { Issue.record("ready again"); return }
        #expect(again.maps !== fitted.maps)
        #expect(again.center.latitude == moved.latitude && again.center.longitude == moved.longitude && again.zoom == 12)

        model.load(viewSize: CGSize(width: 200, height: 200))
        guard case .ready(let resized) = model.state else { Issue.record("ready resized"); return }
        #expect(resized.center.latitude != moved.latitude)
    }

    @Test("where a map that follows picks looks is remembered as its camera, not as where it next opens")
    func seenIsNotKept() throws {
        let (library, _) = try MapTestSupport.library()
        let source = try MapTestSupport.folder()
        library.add([try MapTestSupport.storeFile(named: "a.gmk", in: source)])
        let model = RouteMapViewModel(route: try MapTestSupport.route(), library: library)
        model.load(viewSize: size)
        guard case .ready(let fitted) = model.state else { Issue.record("ready"); return }
        let stretch = Coordinate(latitude: 47.2, longitude: 9.6)
        model.see(center: stretch, zoom: 14)
        #expect(model.camera == MapCamera(center: stretch, zoom: 14))

        library.add([try MapTestSupport.storeFile(named: "b.gmk", in: source)])
        model.load(viewSize: size)
        guard case .ready(let again) = model.state else { Issue.record("ready again"); return }
        #expect(again.center.latitude == fitted.center.latitude && again.zoom == fitted.zoom)
    }
}
