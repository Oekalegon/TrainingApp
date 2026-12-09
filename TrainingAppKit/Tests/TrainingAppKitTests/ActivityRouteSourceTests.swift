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
}
