import Elevation
import Foundation
import GeoCore
import Testing

@testable import TrainingAppKit

@Suite("The maps' heights (IOS-165)")
struct MapHeightsTests {
    private let today = Date(timeIntervalSince1970: 1_800_000_000)

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "map-heights-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func tile(_ latitude: Double, _ longitude: Double) -> TileID {
        TileID.containing(Coordinate(latitude: latitude, longitude: longitude), zoom: MapBlockNeeds.blockZoom)!
    }

    /// A block's box, and a coarse grid over it at 100 m.
    private func write(_ tile: TileID, to files: HeightFiles, height: Float = 100) throws {
        let box = BoundingBox(south: tile.southEast.latitude, west: tile.northWest.longitude, north: tile.northWest.latitude, east: tile.southEast.longitude)
        let step = 0.01
        let rows = Int((box.north - box.south) / step) + 3, columns = Int((box.east - box.west) / step) + 3
        let raster = ElevationRaster(
            north: box.north + step, west: box.west - step, latitudeStep: step, longitudeStep: step, rows: rows, columns: columns,
            heights: Array(repeating: height, count: rows * columns))
        try files.write(HeightGrid.make(box: box, rasters: [raster]), x: tile.x, y: tile.y, made: today)
    }

    private func box(round tile: TileID) -> BoundingBox {
        let middle = Coordinate(
            latitude: (tile.northWest.latitude + tile.southEast.latitude) / 2, longitude: (tile.northWest.longitude + tile.southEast.longitude) / 2)
        return BoundingBox(south: middle.latitude - 0.01, west: middle.longitude - 0.01, north: middle.latitude + 0.01, east: middle.longitude + 0.01)
    }

    @Test("A frame gets the grids of the blocks it touches, reduced as asked; blocks without one give none")
    func grids() throws {
        let files = HeightFiles(folder: try folder())
        let here = tile(52.1, 5.1)
        try write(here, to: files)
        let heights = MapHeights(files: files)
        let full = try #require(heights.grids(covering: box(round: here), reduction: 1).first)
        #expect(full == files.grid(x: here.x, y: here.y))
        let reduced = try #require(heights.grids(covering: box(round: here), reduction: 4).first)
        #expect(reduced == full.reduced(by: 4))
        // Across the edge to the block east, which has no grid.
        let edge = BoundingBox(south: 52.1, west: here.southEast.longitude - 0.01, north: 52.11, east: here.southEast.longitude + 0.01)
        #expect(heights.grids(covering: edge, reduction: 1) == [full])
        #expect(heights.grids(covering: box(round: tile(40, 3)), reduction: 1).isEmpty)
    }

    @Test("What was read is kept until it is reloaded, also a block that had none")
    func reload() throws {
        let files = HeightFiles(folder: try folder())
        let here = tile(52.1, 5.1)
        let heights = MapHeights(files: files)
        #expect(heights.grids(covering: box(round: here), reduction: 1).isEmpty)
        try write(here, to: files)
        #expect(heights.grids(covering: box(round: here), reduction: 1).isEmpty, "the block was remembered as having none")
        heights.reload()
        #expect(heights.grids(covering: box(round: here), reduction: 1).count == 1)
        try write(here, to: files, height: 300)
        #expect(heights.grids(covering: box(round: here), reduction: 1).first?.height(at: Coordinate(latitude: 52.1, longitude: 5.1)) == 100)
        heights.reload()
        #expect(heights.grids(covering: box(round: here), reduction: 1).first?.height(at: Coordinate(latitude: 52.1, longitude: 5.1)) == 300)
    }

    @Test("Past the limit the least recently used grid goes first, and is read again when asked")
    func limit() throws {
        let files = HeightFiles(folder: try folder())
        let first = tile(52.1, 5.1), second = tile(52.1, 5.9)
        try write(first, to: files)
        try write(second, to: files)
        let one = try #require(files.grid(x: first.x, y: first.y))
        // Room for one full grid only.
        let heights = MapHeights(files: files, limit: one.rows * one.columns * 2 + 10)
        #expect(heights.grids(covering: box(round: first), reduction: 1).count == 1)
        #expect(heights.grids(covering: box(round: second), reduction: 1).count == 1)
        try FileManager.default.removeItem(at: files.url(x: first.x, y: first.y))
        #expect(heights.grids(covering: box(round: second), reduction: 1).count == 1, "the last one read is kept")
        #expect(heights.grids(covering: box(round: first), reduction: 1).isEmpty, "the first one went, and its file is gone")
    }

    @Test("A change of the grids counts up, so the maps draw again")
    @MainActor
    func revision() {
        let before = MapTerrainState.shared.revision
        MapTerrainState.shared.heightsChanged()
        #expect(MapTerrainState.shared.revision == before + 1)
    }
}
