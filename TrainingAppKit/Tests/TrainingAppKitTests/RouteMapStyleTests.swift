import MapStyle
import Testing

@testable import TrainingAppKit

@Suite("The style of the route's map")
struct RouteMapStyleTests {
    @Test func aPictureHasNoLabelsAndTheZoomableMapHasThem() {
        #expect(RouteMapView.style(showsCredit: true, showsLabels: false).labels.maximumCount == 0)
        #expect(RouteMapView.style(showsCredit: true, showsLabels: true).labels == MapStyle.standard.labels)
    }

    @Test func theCreditIsHiddenOnlyWhenTheCallerShowsIt() {
        #expect(RouteMapView.style(showsCredit: false, showsLabels: true).attribution == .hidden)
        #expect(RouteMapView.style(showsCredit: true, showsLabels: true).attribution == MapStyle.standard.attribution)
    }
}
