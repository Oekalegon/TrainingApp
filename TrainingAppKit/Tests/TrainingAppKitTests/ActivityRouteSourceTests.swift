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
            library: library, asksMac: { true },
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
        let asked = RouteMapViewModel(route: line, library: library, asksMac: true)
        let gpx = RouteMapViewModel(route: line, library: library)

        #expect(asked.outsideMapsText.contains("Your Mac is asked"))
        #expect(!gpx.outsideMapsText.contains("Mac"))
    }
}
