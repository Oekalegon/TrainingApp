import CoreGraphics
import GeoCore
import Testing
import Tracks
@testable import TrainingAppKit

@Suite("RouteSketch (IOS-118)")
struct RouteSketchTests {
    private func route(_ coordinates: [(Double, Double)], segmentStarts: [Int]? = nil) throws -> Route {
        try Route(
            points: coordinates.map { TrackPoint(coordinate: Coordinate(latitude: $0.0, longitude: $0.1)) },
            segmentStarts: segmentStarts)
    }

    @Test("fits the route between the insets, centred, keeping its shape")
    func fits() throws {
        // Twice as wide as tall (near the equator, where Mercator hardly stretches).
        let line = try route([(0, 0), (0.01, 0.02)])

        let lines = RouteSketch.lines(
            of: line, in: CGSize(width: 248, height: 300), topInset: 50, bottomInset: 50, margin: 24)

        let points = try #require(lines.first)
        #expect(lines.count == 1)
        // The width (200 between the margins) decides; the height follows the shape.
        #expect(abs(points[0].x - 24) < 0.5)
        #expect(abs(points[1].x - 224) < 0.5)
        #expect(abs((points[0].y - points[1].y) - 100) < 0.5)
        // North is up, and the route is centred between the insets.
        #expect(points[1].y < points[0].y)
        #expect(abs((points[0].y + points[1].y) / 2 - 150) < 0.5)
    }

    @Test("keeps the route's segments apart")
    func segments() throws {
        let line = try route([(0, 0), (0, 0.01), (0.01, 0.01), (0.01, 0)], segmentStarts: [0, 2])

        let lines = RouteSketch.lines(of: line, in: CGSize(width: 300, height: 300), topInset: 0, bottomInset: 0)

        #expect(lines.map(\.count) == [2, 2])
    }

    @Test("draws nothing in a view too small, and a point for a route that stays put")
    func edges() throws {
        let line = try route([(0, 0), (0.01, 0.01)])
        #expect(RouteSketch.lines(of: line, in: CGSize(width: 40, height: 300), topInset: 0, bottomInset: 0).isEmpty)

        let still = try route([(1, 1), (1, 1)])
        let points = try #require(
            RouteSketch.lines(of: still, in: CGSize(width: 300, height: 300), topInset: 0, bottomInset: 0).first)
        #expect(points.allSatisfy { $0 == CGPoint(x: 150, y: 150) })
    }
}
