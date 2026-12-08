import Testing
@testable import TrainingAppKit

@Suite("MoreRoute")
struct MoreRouteTests {
    @Test("the Watch permission banner opens Apple Watch, then Synchronisation (MVP2-123, IOS-112)")
    func watchSettingsPath() {
        #expect(MoreRoute.watchSettings == [.appleWatch, .synchronisation])
    }

    @Test("every route has its own title and icon")
    func titlesAndIconsAreDistinct() {
        let routes: [MoreRoute] = [
            .plans, .workoutLibrary, .personalInformation, .heartRateZones, .paceZones, .appleHealth, .mac, .mapData,
            .appleWatch, .synchronisation, .watchAlerts, .watchScreens, .calendar, .developer,
        ]

        #expect(Set(routes.map(\.title)).count == routes.count)
        #expect(Set(routes.map(\.systemImage)).count == routes.count)
    }
}
