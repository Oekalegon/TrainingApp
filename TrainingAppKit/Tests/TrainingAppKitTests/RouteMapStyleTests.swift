import MapStyle
import FeatureStore
import Testing

@testable import TrainingAppKit

@Suite("The style of the route's map")
struct RouteMapStyleTests {
    @Test func aPictureHasNoLabelsAndTheZoomableMapHasThem() {
        #expect(RouteMapView.style(showsCredit: true, showsLabels: false, mapType: .standard, isNight: false).labels.maximumCount == 0)
        #expect(RouteMapView.style(showsCredit: true, showsLabels: true, mapType: .standard, isNight: false).labels == MapStyle.standard.labels)
    }

    @Test func theCreditIsHiddenOnlyWhenTheCallerShowsIt() {
        #expect(RouteMapView.style(showsCredit: false, showsLabels: true, mapType: .standard, isNight: false).attribution == .hidden)
        #expect(RouteMapView.style(showsCredit: true, showsLabels: true, mapType: .standard, isNight: false).attribution == MapStyle.standard.attribution)
    }

    @Test(arguments: MapType.tiles)
    func aPictureHasNoParkBordersButKeepsNationalAndStateBorders(type: MapType) {
        let picture = RouteMapView.style(showsCredit: true, showsLabels: false, mapType: type, isNight: false)
        let map = RouteMapView.style(showsCredit: true, showsLabels: true, mapType: type, isNight: false)
        for border in FeatureClass.protectedAreaBorders {
            #expect(picture.classes[border] == nil)
            #expect(map.classes[border] != nil)
        }
        #expect(picture.classes[.countryBorder] == map.classes[.countryBorder])
        #expect(picture.classes[.boundary] == map.classes[.boundary])
    }
}
