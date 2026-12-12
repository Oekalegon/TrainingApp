import Foundation
import Testing
import TrainingCore

@testable import TrainingAppKit

@Suite("Whether an activity started at night (IOS-149)")
struct ActivityStartedAtNightTests {
    private let amsterdam = GeographicBounds(minLatitude: 52.34, maxLatitude: 52.38, minLongitude: 4.84, maxLongitude: 4.90)

    private func viewModel(start: Date, bounds: GeographicBounds?) -> ActivityDetailViewModel {
        let activity = Activity(source: .manual, sport: .running, start: start, duration: 1_800, geographicBounds: bounds)
        return ActivityDetailViewModel(activity: activity, athlete: AthleteProfile.fixture(timeZoneIdentifier: "Europe/Amsterdam"))
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Amsterdam"))
        return try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
    }

    @Test("by the sun where the route is: noon is day, midnight is night")
    func noonAndMidnight() throws {
        #expect(!viewModel(start: try date(6, 21, 12), bounds: amsterdam).startedAtNight)
        #expect(viewModel(start: try date(6, 21, 0, 30), bounds: amsterdam).startedAtNight)
    }

    @Test("in a Dutch summer 20:00 is still day and 23:00 is night; in winter 17:00 is night")
    func followsTheSeason() throws {
        #expect(!viewModel(start: try date(6, 21, 20), bounds: amsterdam).startedAtNight)
        #expect(viewModel(start: try date(6, 21, 23), bounds: amsterdam).startedAtNight)
        #expect(viewModel(start: try date(12, 21, 17), bounds: amsterdam).startedAtNight)
        #expect(!viewModel(start: try date(12, 21, 12), bounds: amsterdam).startedAtNight)
    }

    @Test("around sunrise: Amsterdam, 21 June, the sun rises about 05:20 local time")
    func sunrise() throws {
        #expect(viewModel(start: try date(6, 21, 5, 0), bounds: amsterdam).startedAtNight)
        #expect(!viewModel(start: try date(6, 21, 5, 45), bounds: amsterdam).startedAtNight)
    }

    @Test("without a route the clock decides: 19:00 to 7:00")
    func clockFallback() throws {
        #expect(viewModel(start: try date(6, 21, 19), bounds: nil).startedAtNight)
        #expect(viewModel(start: try date(6, 21, 6, 59), bounds: nil).startedAtNight)
        #expect(!viewModel(start: try date(6, 21, 12), bounds: nil).startedAtNight)
    }
}
