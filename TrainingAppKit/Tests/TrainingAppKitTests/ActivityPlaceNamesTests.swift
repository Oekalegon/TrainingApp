import Foundation
import GeoCore
import Testing
@testable import TrainingAppKit

@Suite("ActivityPlaceNames (IOS-118)")
@MainActor
struct ActivityPlaceNamesTests {
    /// Counts the lookups and answers with the next name.
    private actor Geocoder {
        var calls = 0
        var answers: [String?]
        init(_ answers: [String?]) { self.answers = answers }
        func look() async -> String? {
            calls += 1
            // Long enough for a second request to arrive while this one runs.
            try? await Task.sleep(for: .milliseconds(20))
            return answers.isEmpty ? nil : answers.removeFirst()
        }
    }

    private let utrecht = Coordinate(latitude: 52.09, longitude: 5.12)

    @Test("looks a place up once and keeps it")
    func keeps() async {
        let geocoder = Geocoder(["Utrecht"])
        let names = ActivityPlaceNames(lookup: { _ in await geocoder.look() }, file: nil)
        let id = UUID()

        #expect(await names.name(activityID: id, start: utrecht) == "Utrecht")
        #expect(await names.name(activityID: id, start: utrecht) == "Utrecht")
        #expect(names.cachedName(activityID: id) == "Utrecht")
        #expect(await geocoder.calls == 1)
    }

    @Test("two requests at once look up once")
    func sharesLookup() async {
        let geocoder = Geocoder(["Utrecht"])
        let names = ActivityPlaceNames(lookup: { _ in await geocoder.look() }, file: nil)
        let id = UUID()

        async let first = names.name(activityID: id, start: utrecht)
        async let second = names.name(activityID: id, start: utrecht)

        #expect(await [first, second] == ["Utrecht", "Utrecht"])
        #expect(await geocoder.calls == 1)
    }

    @Test("a failed lookup isn't kept, and is tried again")
    func retries() async {
        let geocoder = Geocoder([nil, "Utrecht"])
        let names = ActivityPlaceNames(lookup: { _ in await geocoder.look() }, file: nil)
        let id = UUID()

        #expect(await names.name(activityID: id, start: utrecht) == nil)
        #expect(await names.name(activityID: id, start: utrecht) == "Utrecht")
        #expect(await geocoder.calls == 2)
    }

    @Test("names are kept in the file between runs")
    func file() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let id = UUID()
        _ = await ActivityPlaceNames(lookup: { _ in "Utrecht" }, file: file).name(activityID: id, start: utrecht)

        let reopened = ActivityPlaceNames(lookup: { _ in nil }, file: file)

        #expect(reopened.cachedName(activityID: id) == "Utrecht")
    }

    @Test("a course's names are kept under where it starts, so a moved start is looked up again (APP-88)")
    func startKey() {
        let start = Coordinate(latitude: 52.0907, longitude: 5.1214)
        #expect(ActivityPlaceNames.key(start: start) == ActivityPlaceNames.key(
            start: Coordinate(latitude: 52.0909, longitude: 5.1212)))
        #expect(ActivityPlaceNames.key(start: start) != ActivityPlaceNames.key(
            start: Coordinate(latitude: 52.1000, longitude: 5.1214)))
        #expect(ActivityPlaceNames.key(start: start) != ActivityPlaceNames.key(
            start: Coordinate(latitude: -52.0907, longitude: -5.1214)))
    }

    @Test("a place is written with its country, and once when they are the same (APP-88)")
    func located() {
        #expect(ActivityPlaceNames.located(place: "Utrecht", country: "Netherlands") == "Utrecht, Netherlands")
        #expect(ActivityPlaceNames.located(place: "Monaco", country: "Monaco") == "Monaco")
        #expect(ActivityPlaceNames.located(place: nil, country: "Norway") == "Norway")
        #expect(ActivityPlaceNames.located(place: nil, country: nil) == nil)
    }
}
