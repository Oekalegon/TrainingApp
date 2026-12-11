import Foundation
import MapStyle
import Testing

@testable import TrainingAppKit

@Suite("The map type")
struct MapTypeTests {
    /// The raw values are what is saved: renaming a case must not lose the athlete's choice.
    @Test func rawValuesAreWhatIsSaved() {
        #expect(MapType.allCases.map(\.rawValue) == ["automatic", "standard", "dark", "winter"])
    }

    @Test func aValueNoLongerKnownIsNoType() {
        #expect(MapType(rawValue: "sepia") == nil)
        #expect(MapType(rawValue: "dark") == .dark)
    }

    @Test func eachTypeHasItsOwnStyleAndTitle() {
        #expect(MapType.standard.style(isNight: true) == MapStyle.standard)
        #expect(MapType.dark.style(isNight: false).name == "Dark")
        #expect(MapType.winter.style(isNight: false).name == "Winter")
        #expect(MapType.allCases.map(\.title) == ["Automatic", "Standard", "Dark", "Winter"])
    }

    @Test(arguments: MapType.allCases)
    func theRouteMapUsesTheType(type: MapType) {
        let style = RouteMapView.style(showsCredit: true, showsLabels: true, mapType: type, isNight: false)
        #expect(style.name == type.style(isNight: false).name)
        #expect(style.labels == type.style(isNight: false).labels)
    }

    @Test func theLabelsAndCreditSettingsApplyToEveryType() {
        for type in MapType.allCases {
            #expect(RouteMapView.style(showsCredit: false, showsLabels: false, mapType: type, isNight: false).attribution == .hidden)
            #expect(RouteMapView.style(showsCredit: true, showsLabels: false, mapType: type, isNight: false).labels.maximumCount == 0)
        }
    }

    @Test func automaticIsDarkAtNightAndStandardByDay() {
        #expect(MapType.automatic.resolved(isNight: true) == .dark)
        #expect(MapType.automatic.resolved(isNight: false) == .standard)
    }

    @Test(arguments: [true, false])
    func aChosenTypeIsKeptDayOrNight(isNight: Bool) {
        for type in [MapType.standard, .dark, .winter] { #expect(type.resolved(isNight: isNight) == type) }
    }

    @Test func theMapTabFollowsTheClock() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Amsterdam"))
        let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 12)))
        let midnight = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 23)))
        #expect(!MapType.isNight(at: noon, timeZone: calendar.timeZone))
        #expect(MapType.isNight(at: midnight, timeZone: calendar.timeZone))
    }

    @Test func theStyleOfAutomaticFollowsTheNight() {
        #expect(MapType.automatic.style(isNight: true).name == "Dark")
        #expect(MapType.automatic.style(isNight: false) == MapStyle.standard)
        #expect(MapType.winter.style(isNight: true).name == "Winter")
    }

    @Test func theChooserShowsThreeTilesAndAutomaticSelectsTheOneDrawn() {
        #expect(MapType.tiles == [.standard, .dark, .winter])
        #expect(MapType.automatic.selectedTile(isNight: true) == .dark)
        #expect(MapType.automatic.selectedTile(isNight: false) == .standard)
        #expect(MapType.winter.selectedTile(isNight: true) == .winter)
    }

    @Test func theAutomaticSwitchKeepsTheLookWhenTurnedOff() {
        #expect(MapType.dark.settingAutomatic(true, isNight: false) == .automatic)
        #expect(MapType.automatic.settingAutomatic(false, isNight: true) == .dark)
        #expect(MapType.automatic.settingAutomatic(false, isNight: false) == .standard)
        #expect(MapType.winter.settingAutomatic(false, isNight: true) == .winter)
    }
}
