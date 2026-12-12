import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Courses between iPhone and Mac (MAC-108)")
struct CourseSyncTests {
    private let today = Date(timeIntervalSince1970: 1_700_000_000)

    private func at(_ seconds: Double) -> Date { today.addingTimeInterval(seconds) }

    private func course(_ name: String, id: UUID = UUID(), modified: Date) -> Course {
        var course = Course(
            id: id, name: name,
            points: [CoursePoint(latitude: 47, longitude: 9, altitude: 10), CoursePoint(latitude: 47.01, longitude: 9, altitude: 20)],
            source: .gpx)
        course.modifiedAt = modified
        return course
    }

    private func inbox() -> LinkInbox {
        LinkInbox(directory: FileManager.default.temporaryDirectory.appending(path: "link-\(UUID().uuidString)"))
    }

    private func sender(_ phone: InMemoryStore) -> LinkSender {
        LinkSender(store: phone, profile: { nil }, asOf: today, courses: phone)
    }

    private func check(_ sender: LinkSender, against receiver: LinkReceiver) async throws -> LinkSender.Pending {
        let (phone, mac) = MemoryLinkChannel.pair()
        let served = Task { try await receiver.serve(mac) }
        let pending = try await sender.check(phone)
        try await served.value
        return pending
    }

    // MARK: The comparison

    @Test("the later change wins, a deletion included; what one side lacks goes to it")
    func plan() {
        let ids = (0..<8).map { _ in UUID() }
        let here = CourseSync.Manifest(
            modified: [ids[0]: at(10), ids[1]: at(5), ids[2]: at(10), ids[3]: at(20), ids[5]: at(1)],
            deleted: [ids[4]: at(30), ids[6]: at(40)])
        let there = CourseSync.Manifest(
            modified: [ids[0]: at(5), ids[1]: at(10), ids[4]: at(20), ids[7]: at(2)],
            deleted: [ids[2]: at(20), ids[3]: at(10), ids[6]: at(50)])
        let plan = CourseSync.plan(here: here, there: there)
        #expect(Set(plan.send) == [ids[0], ids[3], ids[5]])
        #expect(Set(plan.fetch) == [ids[1], ids[7]])
        #expect(plan.deleteHere == [CourseDeletion(id: ids[2], deletedAt: at(20))])
        #expect(plan.deleteThere == [CourseDeletion(id: ids[4], deletedAt: at(30))])
    }

    @Test("the same change, a little off after its way through a store, is left alone; a deletion only one side knows is passed on")
    func sameAndUnknown() {
        let same = UUID(), goneHere = UUID(), goneThere = UUID()
        let here = CourseSync.Manifest(modified: [same: at(10)], deleted: [goneHere: at(3)])
        let there = CourseSync.Manifest(modified: [same: at(10.0004)], deleted: [goneThere: at(4)])
        let plan = CourseSync.plan(here: here, there: there)
        #expect(plan.send.isEmpty && plan.fetch.isEmpty)
        #expect(plan.deleteThere == [CourseDeletion(id: goneHere, deletedAt: at(3))])
        #expect(plan.deleteHere == [CourseDeletion(id: goneThere, deletedAt: at(4))])
        #expect(CourseSync.plan(here: here, there: here).isEmpty)
    }

    // MARK: Over the link

    @Test("a check brings both lists together, keeping each course's time of change; the next finds nothing to do")
    func bothWays() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        let fromPhone = course("Phone Loop", modified: at(1))
        let fromMac = course("Mac Loop", modified: at(2))
        let shared = UUID()
        try await phone.saveCourse(fromPhone)
        try await mac.saveCourse(fromMac)
        try await phone.saveCourse(course("Old Name", id: shared, modified: at(3)))
        try await mac.saveCourse(course("New Name", id: shared, modified: at(4)))
        let receiver = LinkReceiver(inbox: inbox(), store: mac, courses: mac)
        let sender = sender(phone)

        let first = try await check(sender, against: receiver)
        #expect(first.coursesChangedHere == 2)
        #expect(first.isEmpty)
        #expect(Set(try await phone.courseSummaries().map(\.name)) == ["Phone Loop", "Mac Loop", "New Name"])
        #expect(Set(try await mac.courseSummaries().map(\.name)) == ["Phone Loop", "Mac Loop", "New Name"])
        #expect(try await mac.course(id: fromPhone.id)?.modifiedAt == at(1))
        #expect(try await phone.course(id: fromMac.id) == fromMac)

        #expect(try await check(sender, against: receiver).coursesChangedHere == 0)
        #expect(try await CourseSync.Manifest.of(phone) == CourseSync.Manifest.of(mac))
    }

    @Test("a deletion goes across both ways, and a course changed after the other side deleted it comes back")
    func deletions() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        let a = course("A", modified: at(1)), b = course("B", modified: at(1)), c = course("C", modified: at(1))
        for store in [phone, mac] {
            for course in [a, b, c] { try await store.saveCourse(course) }
        }
        try await phone.deleteCourse(id: a.id, at: at(5))
        try await mac.deleteCourse(id: b.id, at: at(5))
        try await mac.deleteCourse(id: c.id, at: at(5))
        try await phone.saveCourse(course("C again", id: c.id, modified: at(6)))
        let receiver = LinkReceiver(inbox: inbox(), store: mac, courses: mac)

        let pending = try await check(sender(phone), against: receiver)

        #expect(pending.coursesChangedHere == 1)
        #expect(try await phone.courseSummaries().map(\.name) == ["C again"])
        #expect(try await mac.courseSummaries().map(\.name) == ["C again"])
        #expect(Set(try await mac.courseDeletions().map(\.id)) == [a.id, b.id])
    }

    @Test("a Mac without courses, or an iPhone that keeps none, compares nothing")
    func withoutStores() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        try await phone.saveCourse(course("A", modified: at(1)))
        let pending = try await check(sender(phone), against: LinkReceiver(inbox: inbox(), store: mac))
        #expect(pending.coursesChangedHere == 0)
        #expect(try await mac.courseSummaries().isEmpty)
        let plain = LinkSender(store: phone, profile: { nil }, asOf: today)
        #expect(try await check(plain, against: LinkReceiver(inbox: inbox(), store: mac, courses: mac)).coursesChangedHere == 0)
        #expect(try await mac.courseSummaries().isEmpty)
    }

    @Test("the Mac counts the courses a session stored, which the calendar shows but which change no workout")
    func macSummary() {
        var summary = LinkReceiver.Summary()
        summary.courses = 2
        #expect(!summary.changedSomething)
        #expect(summary.changesWhatIsShown)
    }

    @Test("a check that brought courses here tells the app to reload them; one that brought none doesn't")
    func revision() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        try await mac.saveCourse(course("Mac Loop", modified: at(1)))
        let model = MacUploadViewModel(
            secrets: MemorySecrets(),
            connector: MemoryConnector(receiver: LinkReceiver(inbox: inbox(), store: mac, courses: mac)),
            sender: sender(phone), defaults: UserDefaults(suiteName: "link-\(UUID().uuidString)")!
        )
        #expect(await model.pair(code: LinkPairingCode.generate().formatted))
        #expect(model.coursesRevision == 1)
        #expect(try await phone.courseSummaries().map(\.name) == ["Mac Loop"])
        model.appWasClosed()
        await model.check(asOf: today)
        #expect(model.coursesRevision == 1)
    }

    @Test("an upload compares the courses too, before the workouts go")
    func upload() async throws {
        let phone = InMemoryStore(), mac = InMemoryStore()
        try await phone.saveCourse(course("Phone Loop", modified: at(1)))
        try await mac.saveCourse(course("Mac Loop", modified: at(2)))
        let receiver = LinkReceiver(inbox: inbox(), store: mac, courses: mac)
        let (phoneEnd, macEnd) = MemoryLinkChannel.pair()
        let served = Task { try await receiver.serve(macEnd) }
        let sent = try await sender(phone).upload(phoneEnd)
        _ = try await served.value
        #expect(sent.coursesChangedHere == 1)
        #expect(Set(try await mac.courseSummaries().map(\.name)) == ["Phone Loop", "Mac Loop"])
        #expect(Set(try await phone.courseSummaries().map(\.name)) == ["Phone Loop", "Mac Loop"])
    }

    @Test("the Mac lets go of a selected course that the iPhone deleted")
    func macSelection() async throws {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store, cycleStore: store, raceStore: store,
            athleteStore: store, trainingPlanStore: store, courseStore: store
        )
        let model = TrainingModel(stores: stores, athlete: .fixture(timeZoneIdentifier: "UTC"))
        let gone = course("Gone", modified: at(1))
        try await store.saveCourse(gone)
        let calendar = MonthCalendarViewModel(model: model, today: today)
        await calendar.load(asOf: today)
        calendar.select(courseID: gone.id)
        #expect(calendar.selectedCourse != nil)
        try await store.deleteCourse(id: gone.id, at: at(2))
        await calendar.load(asOf: today)
        #expect(calendar.selectedCourseID == nil)
    }
}
