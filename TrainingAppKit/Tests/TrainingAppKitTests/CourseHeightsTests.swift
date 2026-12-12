import Elevation
import FeatureStore
import Foundation
import GeoCore
import Synchronization
import Testing
import TrainingCore

@testable import TrainingAppKit

@Suite("Heights for courses (IOS-163)")
struct CourseHeightsTests {
    private let today = Date(timeIntervalSince1970: 1_800_000_000)

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "heights-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The block round Utrecht, and its box.
    private let place = Coordinate(latitude: 52.09, longitude: 5.12)
    private var tile: TileID { TileID.containing(place, zoom: MapBlockNeeds.blockZoom)! }
    private var box: BoundingBox {
        BoundingBox(south: tile.southEast.latitude, west: tile.northWest.longitude, north: tile.northWest.latitude, east: tile.southEast.longitude)
    }

    /// A raster over the block that rises 1 m for every 0.001° north of its south edge.
    private func slope(over box: BoundingBox) -> ElevationRaster {
        let step = 0.002
        let rows = Int((box.north - box.south) / step) + 3, columns = Int((box.east - box.west) / step) + 3
        let north = box.north + step
        return ElevationRaster(
            north: north, west: box.west - step, latitudeStep: step, longitudeStep: step, rows: rows, columns: columns,
            heights: (0..<(rows * columns)).map { Float((north - Double($0 / columns) * step - box.south) * 1000) })
    }

    /// Files with the grid of the block round Utrecht.
    private func filesWithGrid() throws -> HeightFiles {
        let files = HeightFiles(folder: try folder())
        try files.write(HeightGrid.make(box: box, rasters: [slope(over: box)]), x: tile.x, y: tile.y, made: today)
        return files
    }

    // MARK: Files

    @Test("A grid written is listed and read; one fetched is taken only when it reads as a grid")
    func files() throws {
        let files = try filesWithGrid()
        #expect(files.list().map(\.place) == [MapBlockPlace(x: tile.x, y: tile.y)])
        #expect(files.list().first?.made == today)
        #expect(abs((files.grid(x: tile.x, y: tile.y)?.height(at: place) ?? -1) - (place.latitude - box.south) * 1000) < 1)
        #expect(files.grid(x: tile.x + 1, y: tile.y) == nil)

        let phone = HeightFiles(folder: try folder())
        let listed = try #require(files.list().first)
        let incoming = try phone.incomingFile()
        try Data(contentsOf: files.url(x: tile.x, y: tile.y)).write(to: incoming)
        try phone.add(listed, from: incoming)
        #expect(phone.list() == [listed])
        let bad = try phone.incomingFile()
        try Data("not a grid at all, no no".utf8).write(to: bad)
        #expect(throws: (any Error).self) { try phone.add(HeightFile(x: 1, y: 1, bytes: 24, made: today), from: bad) }
        #expect(phone.list() == [listed])
    }

    @Test("Missing grids are those of blocks here that the Mac has and this side hasn't, or made again since")
    func missing() throws {
        let files = try filesWithGrid()
        let here = try #require(files.list().first)
        let other = HeightFile(x: 1, y: 2, bytes: 10, made: today)
        let block = MapBlockPlace(x: tile.x, y: tile.y)
        #expect(files.missing(from: [here, other], blocks: [block]).isEmpty, "the block without a map isn't fetched")
        #expect(files.missing(from: [here, other], blocks: [block, MapBlockPlace(x: 1, y: 2)]) == [other])
        var remade = here
        remade.made = today.addingTimeInterval(60)
        #expect(files.missing(from: [remade], blocks: [block]) == [remade])
    }

    @Test("The lookup reads a block's grid when a place in it is asked for, and none outside the grids")
    func lookup() async throws {
        let lookup = HeightLookup(files: try filesWithGrid())
        #expect(abs((await lookup.height(at: place) ?? -1) - (place.latitude - box.south) * 1000) < 1)
        #expect(await lookup.height(at: Coordinate(latitude: 40, longitude: 5)) == nil)
    }

    // MARK: Filling in a course

    private func course(_ altitudes: [Double?], source: CourseSource = .gpx) -> Course {
        Course(
            name: "Loop",
            points: altitudes.enumerated().map { CoursePoint(latitude: 52.09 + Double($0.offset) * 0.001, longitude: 5.12, altitude: $0.element) },
            source: source, modifiedAt: today)
    }

    @Test("Points without a height get one; those with one keep it; a course with all its heights is left alone")
    func filled() async throws {
        let lookup = HeightLookup(files: try filesWithGrid())
        let filled = try #require(await CourseHeights.filled(course([nil, 7, nil])) { await lookup.height(at: $0) })
        #expect(filled.points[1].altitude == 7)
        #expect(abs((filled.points[0].altitude ?? 0) - (52.09 - box.south) * 1000) < 1)
        #expect(abs((filled.points[2].altitude ?? 0) - (52.092 - box.south) * 1000) < 1)
        #expect(await CourseHeights.filled(course([1, 2, 3])) { _ in 5 } == nil)
    }

    @Test("A course is filled in only when every missing height is found")
    func partly() async {
        let some = course([nil, nil])
        #expect(await CourseHeights.filled(some) { $0.latitude < 52.0905 ? 3 : nil } == nil)
        #expect(await CourseHeights.completed(some, lookup: nil) == some)
    }

    @Test("Filling in all the courses saves those that can be, once")
    @MainActor
    func fillAll() async throws {
        let store = InMemoryStore()
        let model = TrainingModel(
            stores: StoreSet(
                activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store,
                athleteStore: store, trainingPlanStore: store, routeStore: store, courseStore: store),
            athlete: .fixture(timeZoneIdentifier: "UTC"))
        let lacking = try await model.save(course([nil, nil], source: .drawn), asOf: today)
        let whole = try await model.save(course([1, 2]), asOf: today)
        let far = try await model.save(
            Course(name: "Far", points: [CoursePoint(latitude: 40, longitude: 5), CoursePoint(latitude: 40.01, longitude: 5)], source: .gpx),
            asOf: today)
        let lookup = HeightLookup(files: try filesWithGrid())
        let later = today.addingTimeInterval(3600)

        #expect(await CourseHeights.fillAll(in: model, lookup: lookup, asOf: later) == 1)
        #expect(try await model.course(id: lacking.id)?.points.allSatisfy { $0.altitude != nil } == true)
        #expect(model.courses.first { $0.id == lacking.id }?.modifiedAt == later, "the change goes to the other side")
        #expect(model.courses.first { $0.id == whole.id }?.modifiedAt == today)
        #expect(try await model.course(id: far.id)?.points.allSatisfy { $0.altitude == nil } == true)
        #expect(await CourseHeights.fillAll(in: model, lookup: lookup, asOf: later) == 0)
    }

    @Test("A GPX file without heights gets them when it's added, where the grids are here")
    @MainActor
    func imported() async throws {
        let store = InMemoryStore()
        let model = TrainingModel(
            stores: StoreSet(
                activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store,
                athleteStore: store, trainingPlanStore: store, routeStore: store, courseStore: store),
            athlete: .fixture(timeZoneIdentifier: "UTC"))
        let gpx = try folder().appending(path: "loop.gpx")
        try Data("""
            <?xml version="1.0"?><gpx version="1.1" creator="test"><trk><name>Loop</name><trkseg>
            <trkpt lat="52.090" lon="5.12"/><trkpt lat="52.091" lon="5.12"/></trkseg></trk></gpx>
            """.utf8).write(to: gpx)
        let course = try await CoursesViewModel.importCourse(
            from: gpx, into: model, asOf: today, heights: HeightLookup(files: try filesWithGrid()))
        #expect(course.points.allSatisfy { $0.altitude != nil })
    }

    // MARK: Drawing

    @Test("While drawing, new points get heights, a straight leg one every 60 m, so the climb shows")
    @MainActor
    func drawing() async throws {
        let lookup = HeightLookup(files: try filesWithGrid())
        let drawing = CourseDrawing(pathFinder: nil)
        drawing.heights = { await lookup.height(at: $0) }
        drawing.add(Coordinate(latitude: 52.09, longitude: 5.12))
        drawing.add(Coordinate(latitude: 52.093, longitude: 5.12))
        await drawing.settled()
        // 333 m north: five points between the ends.
        #expect(drawing.points.count == 7)
        #expect(drawing.points.allSatisfy { $0.altitude != nil })
        #expect(abs((drawing.climb ?? 0) - 3) < 0.5)
    }

    // MARK: The link

    @Test("A check lists the Mac's grids, and a fetch brings them whole")
    func link() async throws {
        let mac = try filesWithGrid()
        let phone = HeightFiles(folder: try folder())
        let base = try folder()
        let receiver = LinkReceiver(
            inbox: LinkInbox(directory: base.appending(path: "inbox")), store: InMemoryStore(), heights: mac)
        let sender = LinkSender(store: InMemoryStore(), profile: { nil })

        let (checkPhone, checkMac) = MemoryLinkChannel.pair()
        let served = Task { try await receiver.serve(checkMac) }
        let pending = try await sender.check(checkPhone)
        try await served.value
        #expect(pending.heights == mac.list())

        let set = StoreManifest(
            formatVersion: 1, classifierVersion: 1, storageZoom: 13, blockZoom: 9, bands: ZoomBand.allCases,
            profile: "full", attribution: "", blocks: [])
        let (fetchPhone, fetchMac) = MemoryLinkChannel.pair()
        let fetching = Task { try await receiver.serve(fetchMac) }
        let missingThere = HeightFile(x: 3, y: 3, bytes: 10, made: today)
        try await sender.fetch(
            [], of: set, into: MacMapBlocks(folder: base.appending(path: "blocks")), on: fetchPhone,
            heights: pending.heights + [missingThere], into: phone)
        try await fetching.value
        #expect(phone.list() == mac.list(), "the one the Mac hasn't is skipped")
        #expect(phone.grid(x: tile.x, y: tile.y) == mac.grid(x: tile.x, y: tile.y))
    }
}
