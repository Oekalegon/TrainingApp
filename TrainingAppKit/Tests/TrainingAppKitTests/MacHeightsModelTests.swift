#if os(macOS)
import Elevation
import Foundation
import GeoCore
import Synchronization
import Testing

@testable import TrainingAppKit

@Suite("The Mac's heights of its blocks (IOS-163)")
struct MacHeightsModelTests {
    private let today = Date(timeIntervalSince1970: 1_800_000_000)

    /// A source with a flat square of 100 m at every cell but those listed as sea, counting the cells asked for; one
    /// cell can fail.
    private final class Source: ElevationSource {
        let sea: Set<CopernicusDEM.Cell>
        let failing: CopernicusDEM.Cell?
        let asked = Mutex<[CopernicusDEM.Cell]>([])

        init(sea: Set<CopernicusDEM.Cell> = [], failing: CopernicusDEM.Cell? = nil) {
            self.sea = sea
            self.failing = failing
        }

        func raster(for cell: CopernicusDEM.Cell) async throws -> ElevationRaster? {
            asked.withLock { $0.append(cell) }
            if cell == failing { throw URLError(.notConnectedToInternet) }
            if sea.contains(cell) { return nil }
            // Coarse: a sample every 0.1°, one step past the square on every side.
            return ElevationRaster(
                north: Double(cell.south + 1) + 0.1, west: Double(cell.west) - 0.1, latitudeStep: 0.1, longitudeStep: 0.1,
                rows: 13, columns: 13, heights: Array(repeating: 100, count: 169))
        }
    }

    private struct Paused: MapBuildConditions {
        func pauseReason() async -> String? { "On a metered connection" }
    }

    private func files() throws -> HeightFiles {
        let url = FileManager.default.temporaryDirectory.appending(path: "mac-heights-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return HeightFiles(folder: url)
    }

    private func tile(_ latitude: Double, _ longitude: Double) -> TileID {
        TileID.containing(Coordinate(latitude: latitude, longitude: longitude), zoom: MapBlockNeeds.blockZoom)!
    }

    @Test("Each built block without a grid gets one; the squares neighbours share are fetched once")
    func made() async throws {
        let files = try files()
        let source = Source()
        let model = MacHeightsModel(files: files, source: source, now: { [today] in today })
        let first = tile(52.1, 5.1), second = tile(52.1, 5.9)
        #expect(await model.update(built: [first, second]) == 2)
        #expect(Set(files.list().map(\.place)) == [MapBlockPlace(x: first.x, y: first.y), MapBlockPlace(x: second.x, y: second.y)])
        #expect(files.grid(x: first.x, y: first.y)?.height(at: Coordinate(latitude: 52.1, longitude: 5.1)) == 100)
        let asked = source.asked.withLock { $0 }
        #expect(asked.count == Set(asked).count, "no square twice")
        #expect(await model.update(built: [first, second]) == 0, "nothing left to make")
    }

    @Test("A run says how far it is before each block, and ends with nothing to show (IOS-165)")
    func progress() async throws {
        let model = MacHeightsModel(files: try files(), source: Source())
        let seen = Mutex<[HeightsProgress?]>([])
        await model.update(built: [tile(52.1, 5.1), tile(52.1, 5.9)], progress: { step in seen.withLock { $0.append(step) } })
        #expect(seen.withLock { $0 } == [HeightsProgress(made: 0, total: 2), HeightsProgress(made: 1, total: 2), nil])
        #expect(HeightsProgress(made: 1, total: 2).text == "Making heights for hill shading… 1 of 2 blocks")
        #expect(HeightsProgress(made: 0, total: 1).text == "Making heights for hill shading… 0 of 1 block")
        #expect(HeightsProgress(made: 1, total: 4).fraction == 0.25)

        // A paused run shows nothing but its end.
        let paused = MacHeightsModel(files: try files(), source: Source(), conditions: Paused())
        let pausedSeen = Mutex<[HeightsProgress?]>([])
        await paused.update(built: [tile(52.1, 5.1)], progress: { step in pausedSeen.withLock { $0.append(step) } })
        #expect(pausedSeen.withLock { $0 } == [nil])
    }

    @Test("A block over sea has heights of 0, and one that fails doesn't stop the others")
    func seaAndFailure() async throws {
        let files = try files()
        let sea = tile(54.5, 3.5), land = tile(52.1, 5.1), failing = tile(60.1, 10.5)
        let source = Source(sea: [CopernicusDEM.Cell(south: 54, west: 3)], failing: CopernicusDEM.Cell(south: 60, west: 10))
        let model = MacHeightsModel(files: files, source: source)
        #expect(await model.update(built: [failing, sea, land]) == 2)
        #expect(files.grid(x: sea.x, y: sea.y)?.height(at: Coordinate(latitude: 54.5, longitude: 3.5)) == 0)
        #expect(files.grid(x: failing.x, y: failing.y) == nil)
    }

    @Test("A metered connection or little space leaves the heights for later")
    func paused() async throws {
        let files = try files()
        let model = MacHeightsModel(files: files, source: Source(), conditions: Paused())
        #expect(await model.update(built: [tile(52.1, 5.1)]) == 0)
        #expect(files.list().isEmpty)
    }
}
#endif
