import Foundation
import GeoCore
import Synchronization
import Testing
import TrainingCore

@testable import TrainingAppKit

@MainActor
@Suite("A course's map as soon as possible (IOS-160)")
struct CourseMapsTests {
    private let today = Date(timeIntervalSince1970: 1_800_000_000)

    private func day(_ offset: Int) -> Date { today.addingTimeInterval(Double(offset) * 86_400) }

    private func tile(column: Int) -> TileID { TileID(zoom: 9, x: 200 + column * 2, y: 168)! }

    /// A course in the middle of the block of `column`, so that it needs that block only.
    private func course(column: Int, modified: Date? = nil) -> Course {
        let block = tile(column: column)
        let latitude = (block.northWest.latitude + block.southEast.latitude) / 2
        let longitude = (block.northWest.longitude + block.southEast.longitude) / 2
        var course = Course(
            name: "Course \(column)",
            points: [CoursePoint(latitude: latitude, longitude: longitude, altitude: nil),
                     CoursePoint(latitude: latitude + 0.001, longitude: longitude, altitude: nil)],
            source: .gpx)
        course.modifiedAt = modified ?? today
        return course
    }

    private func route(column: Int, day offset: Int) -> ActivityRoute {
        let block = tile(column: column)
        return ActivityRoute(activityID: UUID(), points: [RoutePoint(
            latitude: (block.northWest.latitude + block.southEast.latitude) / 2,
            longitude: (block.northWest.longitude + block.southEast.longitude) / 2,
            altitude: nil, timestamp: day(offset))])
    }

    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "course-maps-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("a course needs the blocks a route along the same points needs")
    func tiles() {
        let course = course(column: 1)
        let route = ActivityRoute(activityID: UUID(), points: course.points.map {
            RoutePoint(latitude: $0.latitude, longitude: $0.longitude, altitude: nil, timestamp: today)
        })
        #expect(MapBlockNeeds.tiles(for: course) == [tile(column: 1)])
        #expect(MapBlockNeeds.tiles(for: course) == MapBlockNeeds.tiles(for: [route]))
    }

    @Test("the iPhone notes a course's blocks once per change, and says when the list grew")
    func noted() async throws {
        let folder = try folder()
        let wanted = WantedMapBlocks(file: folder.appending(path: "wanted.json"), maps: MacMapBlocks(folder: folder))
        #expect(await wanted.note(tiles: [tile(column: 0)]))
        #expect(!(await wanted.note(tiles: [tile(column: 0)])))

        let first = course(column: 1)
        let reads = Mutex(0)
        let read: @Sendable (UUID) async throws -> Course? = { _ in
            reads.withLock { $0 += 1 }
            return first
        }
        try await wanted.note(courses: [first.summary], read: read)
        try await wanted.note(courses: [first.summary], read: read)
        #expect(reads.withLock { $0 } == 1)
        #expect(Set(await wanted.blocks()) == Set([0, 1].map { MapBlockPlace(x: tile(column: $0).x, y: 168) }))
    }

    @Test("a check asks the Mac for the blocks of the iPhone's courses, those just come from the Mac included")
    func asked() async throws {
        let folder = try folder()
        let phone = InMemoryStore(), mac = InMemoryStore()
        try await phone.saveCourse(course(column: 0))
        try await mac.saveCourse(course(column: 1))
        let receiver = LinkReceiver(inbox: LinkInbox(directory: folder.appending(path: "inbox")), store: mac, courses: mac)
        var sender = LinkSender(store: phone, profile: { nil }, courses: phone)
        sender.wanted = WantedMapBlocks(file: folder.appending(path: "wanted.json"), maps: MacMapBlocks(folder: folder))
        let (phoneEnd, macEnd) = MemoryLinkChannel.pair()
        let summary = Mutex(LinkReceiver.Summary())
        let served = Task { try await receiver.serve(macEnd) { new in summary.withLock { $0 = new } } }

        _ = try await sender.check(phoneEnd)
        try await served.value

        #expect(summary.withLock { $0.wantedBlocks } == Set([0, 1].map { MapBlockPlace(x: tile(column: $0).x, y: 168) }))
    }

    @Test("opening a course's map notes its blocks")
    func opened() async throws {
        let (library, _) = try MapTestSupport.library()
        let noted = Mutex<Set<TileID>>([])
        let source = ActivityRouteSource(
            library: library, supply: { .askedOfMac }, route: { _ in nil }, note: { _ in },
            noteTiles: { tiles in noted.withLock { $0.formUnion(tiles) } })
        #expect(source.courseMap(course(column: 2)) != nil)
        await source.noting?.value
        #expect(noted.withLock { $0 } == [tile(column: 2)])
    }

    @Test("the Mac builds asked-for blocks, then planned courses soonest first, then other courses, then the routes")
    func order() async throws {
        let store = InMemoryStore()
        try await store.saveRoute(route(column: 0, day: -1))
        let later = course(column: 1), sooner = course(column: 2), unplanned = course(column: 3)
        for course in [later, sooner, unplanned] { try await store.saveCourse(course) }
        let uses: [UUID: Date] = [later.id: day(9), sooner.id: day(2)]
        let model = MacMapsModel(
            routes: store, builder: FakeBlockBuilder(), courses: store, courseUses: { _ in uses })
        model.request([tile(column: 4)])

        #expect(try await model.missingTiles(asOf: today) == [4, 2, 1, 3, 0].map(tile(column:)))
    }

    @Test("a course's first use is its soonest planned workout or race from today on; past ones don't count")
    func uses() async throws {
        let store = InMemoryStore()
        let course = UUID(), other = UUID()
        let workout = UUID()
        let past = PlannedActivity(workoutID: workout, date: day(-3), courseID: course)
        let soon = PlannedActivity(workoutID: workout, date: day(4), courseID: course)
        var race = Race(name: "Race", date: day(2), priority: .primary, distanceMeters: 10_000)
        race.courseID = course
        var otherRace = Race(name: "Other", date: day(20), priority: .primary, distanceMeters: 5_000)
        otherRace.courseID = other
        try await store.upsert([past, soon])
        try await store.upsert([race, otherRace])

        let found = try await MacStores.courseUses(in: store, asOf: today, calendar: Calendar(identifier: .gregorian))
        #expect(found == [course: day(2), other: day(20)])
    }

    @Test("a course changed here checks the Mac at once; loading the courses, or those from the Mac, doesn't")
    func changedHere() async throws {
        let folder = try folder()
        let phone = InMemoryStore(), mac = InMemoryStore()
        try await mac.saveCourse(course(column: 1))
        let checks = Mutex(0)
        var connector = MemoryConnector(
            receiver: LinkReceiver(inbox: LinkInbox(directory: folder.appending(path: "inbox")), store: mac, courses: mac))
        connector.beforeConnecting = { checks.withLock { $0 += 1 } }
        let model = MacUploadViewModel(
            secrets: MemorySecrets(), connector: connector,
            sender: LinkSender(store: phone, profile: { nil }, asOf: today, courses: phone),
            defaults: UserDefaults(suiteName: "link-\(UUID().uuidString)")!)
        #expect(await model.pair(code: LinkPairingCode.generate().formatted))
        #expect(model.coursesRevision == 1)
        let afterPairing = checks.withLock { $0 }

        // The first list seen, then the one with the course from the Mac: loads, not changes.
        await model.coursesChanged([], asOf: today)
        await model.coursesChanged(try await phone.courseSummaries(), asOf: today)
        #expect(checks.withLock { $0 } == afterPairing)

        let added = course(column: 2)
        try await phone.saveCourse(added)
        await model.coursesChanged(try await phone.courseSummaries(), canCheck: false, asOf: today)
        #expect(checks.withLock { $0 } == afterPairing)
        try await phone.deleteCourse(id: added.id, at: day(1))
        await model.coursesChanged(try await phone.courseSummaries(), asOf: today)
        #expect(checks.withLock { $0 } == afterPairing + 1)
        #expect(try await mac.courseDeletions().map(\.id) == [added.id])
    }
}
