import CoreLocation
import Foundation
import GeoCore
import MapKit

/// A name for the map round a position (MVP4-102): the town, or the coordinates when the geocoder has no answer.
enum PlaceName {
    /// The name of the place near a position.
    ///
    /// The geocoder needs the network and has no time limit of its own, so the lookup is cancelled after `timeout`: a slow answer
    /// must not keep the athlete waiting for a map they asked for, and the coordinates are a fine name.
    ///
    /// - Parameters:
    ///   - coordinate: The position.
    ///   - timeout: How long to wait for the geocoder.
    @MainActor
    static func name(near coordinate: Coordinate, timeout: Duration = .seconds(4)) async -> String {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let request = MKReverseGeocodingRequest(location: location) else { return fallback(coordinate) }
        let timer = Task {
            try? await Task.sleep(for: timeout)
            request.cancel()
        }
        defer { timer.cancel() }
        let items = try? await request.mapItems
        if let name = items?.first?.addressRepresentations?.cityName { return name }
        return fallback(coordinate)
    }

    /// "52.00° N 5.00° E".
    static func fallback(_ coordinate: Coordinate) -> String {
        String(
            format: "%.2f° %@ %.2f° %@", abs(coordinate.latitude), coordinate.latitude >= 0 ? "N" : "S", abs(coordinate.longitude),
            coordinate.longitude >= 0 ? "E" : "W")
    }
}
