import Foundation
import GeoCore
import Testing
@testable import TrainingAppKit

@Suite("Selecting an area to download (MVP4-102)")
struct AreaSelectionTests {
    private let size = CGSize(width: 400, height: 800)
    private let centre = Coordinate(latitude: 47.14, longitude: 9.52)

    @Test("the frame is inside the view, with room for the buttons and the panel")
    func frame() {
        let frame = AreaSelection.frame(in: size)
        #expect(frame.minX > 0 && frame.maxX < size.width && frame.minY > 0 && frame.maxY < size.height)
        #expect(AreaSelection.frame(in: CGSize(width: 10, height: 10)).height == 0)
    }

    @Test("the box is centred on the map's middle, and zooming in makes it smaller")
    func box() throws {
        let frame = AreaSelection.frame(in: size)
        let wide = try #require(AreaSelection(center: centre, zoom: 9, bearing: 0, viewSize: size, frame: frame))
        let close = try #require(AreaSelection(center: centre, zoom: 12, bearing: 0, viewSize: size, frame: frame))
        #expect(abs(wide.center.longitude - centre.longitude) < 0.01)
        #expect(close.box.north - close.box.south < wide.box.north - wide.box.south)
        #expect(wide.box.south < centre.latitude && centre.latitude < wide.box.north)
    }

    @Test("a turned map still gives a box that holds the whole frame")
    func turned() throws {
        let frame = AreaSelection.frame(in: size)
        let north = try #require(AreaSelection(center: centre, zoom: 11, bearing: 0, viewSize: size, frame: frame))
        let turned = try #require(AreaSelection(center: centre, zoom: 11, bearing: 45, viewSize: size, frame: frame))
        #expect(turned.box.east - turned.box.west > north.box.east - north.box.west)
    }

    @Test("what fits the phone follows the kit's limit, and the size is told in kilometres")
    func fits() throws {
        let frame = AreaSelection.frame(in: size)
        let small = try #require(AreaSelection(center: centre, zoom: 13, bearing: 0, viewSize: size, frame: frame))
        let big = try #require(AreaSelection(center: centre, zoom: 6, bearing: 0, viewSize: size, frame: frame))
        #expect(small.fitsPhone && !big.fitsPhone)
        #expect(small.sizeText().hasSuffix("km") && small.sizeText().contains("×"))
        #expect(small.sizeText(locale: Locale(identifier: "en_US")).contains("."))
        #expect(small.sizeText(locale: Locale(identifier: "nl_NL")).contains(","))
    }

    @Test("more room at the bottom makes the frame end higher")
    func bottomRoom() {
        #expect(AreaSelection.frame(in: size, bottomRoom: 400).maxY == 400)
        #expect(AreaSelection.frame(in: size, bottomRoom: 900).height == 0)
    }

    @Test("an area is framed only over a map that is drawn")
    func offered() {
        #expect(MapTabPlan.offersAreaSelection(hasOpenMap: true, hasError: false, hasOverview: false))
        #expect(MapTabPlan.offersAreaSelection(hasOpenMap: false, hasError: false, hasOverview: true))
        #expect(!MapTabPlan.offersAreaSelection(hasOpenMap: false, hasError: true, hasOverview: true))
        #expect(!MapTabPlan.offersAreaSelection(hasOpenMap: false, hasError: false, hasOverview: false))
    }

    @Test("a frame without size, or one over the antimeridian, is no selection")
    func invalid() {
        #expect(AreaSelection(center: centre, zoom: 11, bearing: 0, viewSize: size, frame: .zero) == nil)
        #expect(AreaSelection(center: Coordinate(latitude: 0, longitude: 179.9), zoom: 6, bearing: 0, viewSize: size, frame: AreaSelection.frame(in: size)) == nil)
    }
}
