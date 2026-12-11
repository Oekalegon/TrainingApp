import MapStyle
import Testing

@testable import TrainingAppKit

@Suite("The map type")
struct MapTypeTests {
    /// The raw values are what is saved: renaming a case must not lose the athlete's choice.
    @Test func rawValuesAreWhatIsSaved() {
        #expect(MapType.allCases.map(\.rawValue) == ["standard", "dark", "winter"])
        #expect(MapType.storageKey == "mapType")
    }

    @Test func aValueNoLongerKnownIsNoType() {
        #expect(MapType(rawValue: "sepia") == nil)
        #expect(MapType(rawValue: "dark") == .dark)
    }

    @Test func eachTypeHasItsOwnStyleAndTitle() {
        #expect(MapType.standard.style == MapStyle.standard)
        #expect(MapType.dark.style.name == "Dark")
        #expect(MapType.winter.style.name == "Winter")
        #expect(MapType.allCases.map(\.title) == ["Standard", "Dark", "Winter"])
    }

    @Test(arguments: MapType.allCases)
    func theRouteMapUsesTheType(type: MapType) {
        let style = RouteMapView.style(showsCredit: true, showsLabels: true, mapType: type)
        #expect(style.name == type.style.name)
        #expect(style.labels == type.style.labels)
    }

    @Test func theLabelsAndCreditSettingsApplyToEveryType() {
        for type in MapType.allCases {
            #expect(RouteMapView.style(showsCredit: false, showsLabels: false, mapType: type).attribution == .hidden)
            #expect(RouteMapView.style(showsCredit: true, showsLabels: false, mapType: type).labels.maximumCount == 0)
        }
    }
}
