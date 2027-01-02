import Foundation
import GeoCore
#if canImport(MapKit)
import MapKit
#endif

/// The place an activity started, such as "Utrecht", for the line under its name on the activity screen (IOS-118).
/// Looked up once per activity from the start of its route and kept, so the activity screen asks the geocoder only
/// the first time it is opened. A lookup that fails (no network) isn't kept, and is tried again next time.
/// A class, so that the environment sees the same one from render to render.
@MainActor
final class ActivityPlaceNames {
    /// Finds the name of the place at a coordinate; `nil` when there is none, or none can be found now.
    typealias Lookup = @Sendable (Coordinate) async -> String?

    private let lookup: Lookup
    /// The file the names are kept in, or `nil` to keep them for this run only.
    private let file: URL?
    private var names: [UUID: String]
    private var pending: [UUID: Task<String?, Never>] = [:]

    /// - Parameters:
    ///   - lookup: Finds a place's name; ``apple`` in the app.
    ///   - file: Where the names are kept between runs; `nil` keeps them in memory.
    init(lookup: @escaping Lookup, file: URL?) {
        self.lookup = lookup
        self.file = file
        names = file.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([UUID: String].self, from: $0) } ?? [:]
    }

    /// The name kept for an activity, without looking it up.
    func cachedName(activityID: UUID) -> String? {
        names[activityID]
    }

    /// The name of the place an activity started at `start`: the kept one, or else looked up and kept. Asked twice at
    /// once for the same activity (the screen opened again while the first lookup runs), it looks up once.
    func name(activityID: UUID, start: Coordinate) async -> String? {
        if let name = names[activityID] { return name }
        if let task = pending[activityID] { return await task.value }
        let lookup = lookup
        let task = Task { await lookup(start) }
        pending[activityID] = task
        let name = await task.value
        pending[activityID] = nil
        if let name {
            names[activityID] = name
            save()
        }
        return name
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(names) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// Where the app keeps the names: in its caches, since they can always be looked up again.
    static var defaultFile: URL {
        URL.cachesDirectory.appending(path: "ActivityPlaceNames.json")
    }

    /// What a course's names are kept under (APP-88): where it starts, to about 100 m, rather than its id, so that a
    /// course whose start was moved (IOS-162, or on the Mac) isn't named after its old one.
    nonisolated static func key(start: Coordinate) -> UUID {
        let latitude = UInt32(bitPattern: Int32((start.latitude * 1_000).rounded()))
        let longitude = UInt32(bitPattern: Int32((start.longitude * 1_000).rounded()))
        let text = String(format: "00000000-0000-0000-%04X-%04X%08X", latitude >> 16, latitude & 0xFFFF, longitude)
        return UUID(uuidString: text)!
    }

    /// A place and its country in a line, either alone without the other, and once when they are the same, as for a
    /// city state.
    nonisolated static func located(place: String?, country: String?) -> String? {
        let parts = [place, country == place ? nil : country].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// Where the app keeps the courses' locations.
    static var courseLocationsFile: URL {
        URL.cachesDirectory.appending(path: "CourseLocations.json")
    }

    #if canImport(MapKit)
    /// Apple's reverse geocoder: the town or city, else the area's name.
    static let apple: Lookup = { coordinate in
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first
        else { return nil }
        return item.addressRepresentations?.cityName ?? item.name
    }

    /// As ``apple``, with the country after it, such as "Utrecht, Netherlands" (APP-88).
    static let appleWithCountry: Lookup = { coordinate in
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first
        else { return nil }
        return located(
            place: item.addressRepresentations?.cityName ?? item.name, country: item.addressRepresentations?.regionName)
    }
    #endif
}
