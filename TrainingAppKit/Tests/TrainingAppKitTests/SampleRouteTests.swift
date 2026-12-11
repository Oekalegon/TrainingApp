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

    @Test func theLengthIsAboutFourKilometres() throws {
        let points = SampleRoute.vondelpark(activityID: UUID()).points
        var metres = 0.0
        for (a, b) in zip(points, points.dropFirst()) {
            let north = (b.latitude - a.latitude) * 111_320
            let east = (b.longitude - a.longitude) * 111_320 * cos(a.latitude * .pi / 180)
            metres += (north * north + east * east).squareRoot()
        }
        #expect((3_500...4_500).contains(metres))
    }

    @Test func aStoredRouteIsKeptAndOnlyAnOutdoorActivityGetsOne() {
        let run = Activity(source: .manual, sport: .running, start: Date(timeIntervalSince1970: 0), duration: 1_800)
        let swim = Activity(source: .manual, sport: .swimming, start: Date(timeIntervalSince1970: 0), duration: 1_800)
        let treadmill = Activity(source: .manual, sport: .running, venue: .indoor(nil), start: Date(timeIntervalSince1970: 0), duration: 1_800)
        let stored = ActivityRoute(activityID: run.id, points: [])
        #expect(SampleRoute.fallback(for: run, stored: stored) == stored)
        #expect(SampleRoute.fallback(for: run, stored: nil)?.activityID == run.id)
        #expect(SampleRoute.fallback(for: swim, stored: nil) == nil)
        #expect(SampleRoute.fallback(for: treadmill, stored: nil) == nil)
        #expect(SampleRoute.fallback(for: nil, stored: nil) == nil)
    }
}
