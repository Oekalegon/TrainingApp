import Foundation
import GeoCore
import Testing
@testable import TrainingAppKit

struct MapCameraTests {
    @Test func theLastCameraIsRemembered() throws {
        let defaults = try #require(UserDefaults(suiteName: "camera-\(UUID().uuidString)"))
        #expect(MapCamera.stored(in: defaults) == nil)
        let camera = MapCamera(center: Coordinate(latitude: 52, longitude: 5), zoom: 13)
        camera.store(in: defaults)
        #expect(MapCamera.stored(in: defaults) == camera)
    }
}
