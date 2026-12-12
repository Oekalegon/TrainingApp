import Foundation
import GeoCore
import Synchronization
import Testing
import TrainingCore

@testable import TrainingAppKit

@MainActor
@Suite("The activity sheet's routes (MVP4-107)")
struct ActivityRouteSourceTests {
    @Test("A route that is read has its blocks noted; a workout without one notes nothing")
    func noted() async throws {
        let (library, _) = try MapTestSupport.library()
        let route = ActivityRoute(activityID: UUID(), points: [
            RoutePoint(latitude: 52.27, longitude: 5.27, altitude: nil, timestamp: .distantPast)
        ])
        let noted = Mutex<[UUID]>([])
        let source = ActivityRouteSource(
            library: library, supply: { .askedOfMac },
            route: { $0 == route.activityID ? route : nil },
            note: { new in noted.withLock { $0.append(new.activityID) } })

        #expect(try await source.route(activityID: UUID()) == nil)
        #expect(source.noting == nil)
        #expect(try await source.route(activityID: route.activityID) == route)
        await source.noting?.value

        #expect(noted.withLock { $0 } == [route.activityID])
    }

    @Test("A route made up for the simulator is read, but its blocks are not noted")
    func fallbackIsNotNoted() async throws {
        let (library, _) = try MapTestSupport.library()
        let made = ActivityRoute(activityID: UUID(), points: [
            RoutePoint(latitude: 52.35, longitude: 4.86, altitude: nil, timestamp: .distantPast)
        ])
        let noted = Mutex<[UUID]>([])
        let source = ActivityRouteSource(
            library: library, supply: { .fixed }, route: { _ in nil },
            note: { new in noted.withLock { $0.append(new.activityID) } }, fallback: { _ in made })

        #expect(try await source.route(activityID: made.activityID) == made)
        #expect(source.noting == nil)
        #expect(noted.withLock { $0 }.isEmpty)
    }

    @Test("Only a map that will be asked of the Mac is promised")
    func promise() throws {
        let (library, _) = try MapTestSupport.library()
        let line = try MapTestSupport.route()
        let asked = RouteMapViewModel(route: line, library: library, supply: .askedOfMac)
        let gpx = RouteMapViewModel(route: line, library: library)
        let mac = RouteMapViewModel(route: line, library: library, supply: .builtHere)

        #expect(asked.outsideMapsText.contains("Your Mac is asked"))
        #expect(!gpx.outsideMapsText.contains("Mac"))
        // The Mac builds it by itself, and says so (MVP4-107, part b).
        #expect(mac.outsideMapsText.contains("built next"))
        #expect(mac.noMapText.contains("built"))
        #expect(!mac.noMapText.contains("More"))
    }

    @Test("Both screens' map: the workout's own route, else its parts', and none without a route")
    func map() async throws {
        let (library, _) = try MapTestSupport.library()
        func recording(_ id: UUID, from start: Double) -> ActivityRoute {
            ActivityRoute(activityID: id, points: (0..<3).map {
                RoutePoint(latitude: 47.1, longitude: start + Double($0) * 0.001, altitude: nil, timestamp: .distantPast)
            })
        }
        let own = UUID(), joined = UUID(), first = UUID(), second = UUID()
        let routes = [own: recording(own, from: 9.50), first: recording(first, from: 9.51), second: recording(second, from: 9.52)]
        let source = ActivityRouteSource(
            library: library, supply: { .builtHere }, route: { routes[$0] }, note: { _ in })

        let ownMap = try #require(await source.map(activityID: own, parts: []))
        #expect(ownMap.route.points.count == 3)
        #expect(ownMap.supply == .builtHere)
        let joinedMap = try #require(await source.map(activityID: joined, parts: [first, second]))
        #expect(joinedMap.route.points.count == 6)
        #expect(await source.map(activityID: UUID(), parts: []) == nil)
    }
}
