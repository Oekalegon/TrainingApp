import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("The activity sheet's route line (MVP4-109)")
struct ActivityRouteLineTests {
    private func recording(_ id: UUID = UUID(), latitudes: [Double], from start: Double = 0) -> ActivityRoute {
        ActivityRoute(activityID: id, points: latitudes.enumerated().map {
            RoutePoint(latitude: $1, longitude: 5, altitude: nil, timestamp: Date(timeIntervalSince1970: start + Double($0)))
        })
    }

    @Test("Fewer than two places is no line, and places off the globe are passed over")
    func tooFew() {
        #expect(ActivityRouteLine.make([]) == nil)
        #expect(ActivityRouteLine.make([recording(latitudes: [52])]) == nil)
        #expect(ActivityRouteLine.make([recording(latitudes: [52, 200])]) == nil)
        #expect(ActivityRouteLine.make([recording(latitudes: [52, 200, 52.1])])?.points.count == 2)
    }

    @Test("A joined activity takes its parts' routes, each a stretch of its own")
    func joined() async throws {
        let joined = UUID(), first = UUID(), indoor = UUID(), second = UUID()
        let routes = [
            first: recording(first, latitudes: [52, 52.01]),
            second: recording(second, latitudes: [52.02, 52.03, 52.04], from: 100),
        ]
        let line = try #require(await ActivityRouteLine.load(of: joined, parts: [first, indoor, second]) { routes[$0] })
        #expect(line.points.count == 5)
        #expect(line.segmentStarts == [0, 2])
    }

    @Test("The activity's own route wins; none, or one that can't be read, is no line")
    func own() async {
        let id = UUID(), part = UUID()
        let routes = [id: recording(id, latitudes: [52, 52.01]), part: recording(part, latitudes: [1, 2, 3])]
        #expect(await ActivityRouteLine.load(of: id, parts: [part]) { routes[$0] }?.points.count == 2)
        #expect(await ActivityRouteLine.load(of: UUID(), parts: []) { routes[$0] } == nil)
        struct Failure: Error {}
        #expect(await ActivityRouteLine.load(of: id, parts: [part]) { _ in throw Failure() } == nil)
    }
}
