import Foundation
import GeoCore

/// Where a map looks, remembered between launches so the Mac's Map view opens where it was last seen.
struct MapCamera: Equatable {
    var center: Coordinate
    var zoom: Double

    private static let key = "lastMapCamera"

    /// The camera kept in `defaults`; `nil` before a map was seen.
    static func stored(in defaults: UserDefaults = .standard) -> MapCamera? {
        guard let values = defaults.array(forKey: key) as? [Double], values.count == 3 else { return nil }
        return MapCamera(center: Coordinate(latitude: values[0], longitude: values[1]), zoom: values[2])
    }

    func store(in defaults: UserDefaults = .standard) {
        defaults.set([center.latitude, center.longitude, zoom], forKey: Self.key)
    }
}
