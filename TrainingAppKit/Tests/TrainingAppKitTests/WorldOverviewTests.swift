import FeatureStore
import Foundation
import GeoCore
import Testing

@testable import TrainingAppKit

/// The world overview kept in the app (MVP4-103): that it is there, and what the Map tab shows with and without a map.
@Suite("World overview")
struct WorldOverviewTests {
    @Test("The overview file is in the app and is a map of the world")
    func isBundled() throws {
        let source = try #require(WorldOverview.source)
        #expect(source.attribution.contains("Natural Earth"))
        #expect(!source.bands.isEmpty)
    }

    @Test("With no map the overview is shown alone, and with a map it goes under it")
    func display() throws {
        let overview = try #require(WorldOverview.source)
        let alone = try #require(WorldOverview.display(over: nil))
        #expect(!(alone is LayeredSource) && alone.attribution == overview.attribution)
        let layered = try #require(WorldOverview.display(over: overview))
        #expect(layered is LayeredSource)
    }
}
