import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("The Edit screen's venue buttons and effort words (IOS-119)")
struct VenueButtonTests {
    @Test("a run offers road, trail, track and treadmill, with a second row for track and trail")
    func running() {
        #expect(VenueButton.row(for: .running) == [.road, .trail, .track, .treadmill])
        #expect(VenueButton.track.variants(for: .running).map(\.venue) == [.indoor(.track), .outdoor(.track)])
        #expect(VenueButton.trail.variants(for: .running).map(\.venue) == [.outdoor(.trail), .outdoor(.offtrail)])
        #expect(VenueButton.road.variants(for: .running).isEmpty)
    }

    @Test("cycling offers road, trail and indoor")
    func cycling() {
        #expect(VenueButton.row(for: .cycling) == [.road, .trail, .indoors])
    }

    @Test("either kind of track or trail keeps its button on")
    func isOn() {
        #expect(VenueButton.track.isOn(for: .indoor(.track)))
        #expect(VenueButton.trail.isOn(for: .outdoor(.offtrail)))
        #expect(!VenueButton.road.isOn(for: .outdoor(nil)))
        #expect(!VenueButton.treadmill.isOn(for: nil))
    }

    @Test("effort reads as easy, moderate or hard with its number", arguments: [
        (1, "Easy 1"), (3, "Easy 3"), (4, "Moderate 4"), (6, "Moderate 6"), (7, "Hard 7"), (10, "Hard 10"),
    ])
    func effort(value: Int, text: String) {
        #expect(RelativeEffort.text(value) == text)
    }
}
