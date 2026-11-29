import FeatureStore
import Foundation
import GeoCore

/// The world overview (MVP4-103): a small map of the whole world, made from Natural Earth (public domain) with GeoMapKit's
/// `geomapkit world-overview`, and kept in the app. It is what the Map tab shows when the athlete has no map, and what is under a
/// map when they zoom out, so there is always something to pan to the place a map is wanted.
enum WorldOverview {
    /// The zoom to look at the athlete's position when there is no map: a region, which the overview can draw.
    static let positionZoom = 6.0

    /// The overview, or `nil` if the file can't be read (the app then behaves as if there were none). Read once.
    static let source: (any CellSource)? = {
        guard let url = Bundle.module.url(forResource: "world-overview", withExtension: "gmk") else { return nil }
        return try? FeatureStoreFile(contentsOf: url)
    }()

    /// What to draw for a map that is open (or none): the map with the overview under it, or the overview alone.
    static func display(over detailed: (any CellSource)?) -> (any CellSource)? {
        guard let overview = source else { return detailed }
        guard let detailed else { return overview }
        return LayeredSource(detailed: detailed, overview: overview)
    }
}
