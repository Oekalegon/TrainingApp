import Foundation
import MapStyle
import Testing
import TrackOverlays

@testable import TrainingAppKit

@Suite("The app's orange (IOS-149)")
struct AppAccentTests {
    @Test func theRouteLineIsOrangeAndTheMarkersAreKept() {
        let style = AppAccent.routeStyle(onDark: false)
        #expect(style.line.color == .init(hex: AppAccent.hex))
        #expect(style.line.color != MapColor(hex: 0x2F6FED))
        #expect(style.start == RouteOverlayStyle.standard.start)
        #expect(style.end == RouteOverlayStyle.standard.end)
    }

    /// The asset catalog holds the same orange as the code, so the controls and the track are one colour.
    @Test func theAccentColorAssetIsTheSameOrange() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("iOS/Resources/Assets.xcassets/AccentColor.colorset/Contents.json")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let colors = try #require(json?["colors"] as? [[String: Any]])
        let components = try #require((colors.first?["color"] as? [String: Any])?["components"] as? [String: String])
        let hex = ["red", "green", "blue"].compactMap { components[$0] }.map { String($0.dropFirst(2)) }.joined()
        #expect(hex.uppercased() == String(AppAccent.hex, radix: 16, uppercase: true))
    }

    @Test func theLineIsThinnerAndTheEdgeQuieterThanTheKits() throws {
        let kit = RouteOverlayStyle.standard.line
        let light = AppAccent.routeStyle(onDark: false).line
        #expect(light.width < kit.width)
        let lightEdge = try #require(light.casing), kitEdge = try #require(kit.casing)
        #expect(lightEdge.extraPoints < kitEdge.extraPoints)
        // Opaque: a translucent edge would make the line itself translucent in the kit's renderer.
        #expect(lightEdge.color.alpha == 1)
    }

    @Test func theEdgeIsDarkOnTheDarkMap() throws {
        let dark = try #require(AppAccent.routeStyle(onDark: true).line.casing)
        let light = try #require(AppAccent.routeStyle(onDark: false).line.casing)
        #expect(dark.color != light.color)
        #expect(dark.color == MapColor(hex: 0x000000))
        #expect(light.color == MapColor(hex: 0xFFFFFF))
    }
}
