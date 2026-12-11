import Foundation
import Testing
import TrainingCore

@testable import TrainingAppKit

@Suite("The simulator's sample route")
struct SampleRouteTests {
    @Test func theRouteBelongsToTheActivityAndIsInOrder() throws {
        let id = UUID()
        let route = SampleRoute.vondelpark(activityID: id)
        #expect(route.activityID == id)
        #expect(route.points.count == SampleRoute.laps * 120 + 1)
        #expect(route.points == route.points.sorted { $0.timestamp < $1.timestamp })
    }

    @Test func itIsAboutFourKilometresAroundThePark() throws {
        let route = SampleRoute.vondelpark(activityID: UUID())
        let bounds = try #require(route.geographicBounds)
        // Amsterdam, a little over a kilometre across.
        #expect((52.35...52.37).contains(bounds.minLatitude) && (52.35...52.37).contains(bounds.maxLatitude))
        #expect((4.85...4.89).contains(bounds.minLongitude) && (4.85...4.89).contains(bounds.maxLongitude))
        let last = try #require(route.points.last), first = try #require(route.points.first)
        let seconds = last.timestamp.timeIntervalSince(first.timestamp)
        // About 3 m/s over about 4 km.
        #expect((1_100...1_600).contains(seconds))
    }

    @Test func theLoopCloses() throws {
        let route = SampleRoute.vondelpark(activityID: UUID())
        let first = try #require(route.points.first), last = try #require(route.points.last)
        #expect(abs(first.latitude - last.latitude) < 1e-9 && abs(first.longitude - last.longitude) < 1e-9)
    }
}
