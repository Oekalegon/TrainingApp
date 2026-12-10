import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Activity weather line")
struct ActivityWeatherLineTests {
    private let british = Locale(identifier: "en_GB")

    @Test("temperature with the condition's symbol, and humidity as its own figure")
    func full() throws {
        let line = try #require(ActivityWeatherLine(
            Weather(temperatureCelsius: 14.4, humidity: 0.83, condition: .partlyCloudy), locale: british
        ))
        #expect(line.weather?.value == "14°C")
        #expect(line.weather?.symbolName == "cloud.sun.fill")
        #expect(line.weather?.accessibilityLabel == "Weather: Partly cloudy, 14 degrees Celsius")
        #expect(line.humidity?.value == "83%")
        #expect(line.humidity?.accessibilityLabel == "Humidity: 83%")
    }

    @Test("the temperature follows the locale's unit, a condition alone is named, and a missing figure is left out")
    func variants() throws {
        let american = try #require(ActivityWeatherLine(Weather(temperatureCelsius: 10), locale: Locale(identifier: "en_US")))
        #expect(american.weather?.value == "50°F")
        #expect(american.weather?.symbolName == "sun.max.fill")
        #expect(american.humidity == nil)
        #expect(ActivityWeatherLine(Weather(condition: .snow), locale: british)?.weather?.value == "Snow")
        #expect(ActivityWeatherLine(Weather(humidity: 0.5), locale: british)?.weather == nil)
    }

    @Test("at night the sun is a moon, with or without a condition")
    func night() {
        func symbol(_ condition: WeatherCondition?) -> String? {
            ActivityWeatherLine(Weather(temperatureCelsius: 8, condition: condition), isNight: true)?.weather?.symbolName
        }
        #expect(symbol(nil) == "moon.stars.fill")
        #expect(symbol(.clear) == "moon.stars.fill")
        #expect(symbol(.partlyCloudy) == "cloud.moon.fill")
        #expect(symbol(.cloudy) == "cloud.fill")
    }

    @Test("night follows the sun where the activity was, and the clock without a route")
    func daylight() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let amsterdam = GeographicBounds(minLatitude: 52.3, maxLatitude: 52.4, minLongitude: 4.8, maxLongitude: 5.0)
        let format = ISO8601DateFormatter()
        func isNight(_ time: String, bounds: GeographicBounds?) throws -> Bool {
            Daylight.isNight(at: try #require(format.date(from: time)), bounds: bounds, timeZone: utc)
        }
        // Sunset in Amsterdam is about 21:00 UTC in June and 15:30 UTC in December.
        #expect(try !isNight("2026-06-21T20:00:00Z", bounds: amsterdam))
        #expect(try isNight("2026-12-21T17:00:00Z", bounds: amsterdam))
        #expect(try !isNight("2026-12-21T12:00:00Z", bounds: amsterdam))
        #expect(try isNight("2026-06-21T20:00:00Z", bounds: nil))
        #expect(try !isNight("2026-12-21T17:00:00Z", bounds: nil))
    }

    @Test("only outdoor activities show the weather")
    func outdoorsOnly() {
        #expect(ActivityWeatherLine.isShown(sport: .running, venue: nil))
        #expect(ActivityWeatherLine.isShown(sport: .running, venue: .outdoor(.trail)))
        #expect(!ActivityWeatherLine.isShown(sport: .running, venue: .indoor(.treadmill)))
        #expect(!ActivityWeatherLine.isShown(sport: .strength, venue: nil))
        #expect(!ActivityWeatherLine.isShown(sport: .swimming, venue: nil))
        #expect(ActivityWeatherLine.isShown(sport: .swimming, venue: .outdoor(nil)))
    }

    @Test("every condition with a sun has a moon at night")
    func nightSymbols() {
        for condition in WeatherCondition.allCases {
            let symbol = ActivityWeatherLine(Weather(condition: condition), isNight: true)?.weather?.symbolName
            #expect(symbol?.contains("sun") == false, "\(condition)")
        }
    }

    @Test("the screen's weather follows the venue as set, and the time at the route")
    @MainActor
    func screen() {
        let amsterdam = GeographicBounds(minLatitude: 52.3, maxLatitude: 52.4, minLongitude: 4.8, maxLongitude: 5.0)
        let activity = Activity(
            source: .manual, sport: .running, start: Date(timeIntervalSince1970: 1_797_872_400),  // 21 Dec 2026, 17:00 UTC
            duration: 600, geographicBounds: amsterdam, weather: Weather(temperatureCelsius: 4)
        )
        let viewModel = ActivityDetailViewModel(
            activity: activity, athlete: .fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        )

        #expect(viewModel.weatherLine(sport: .running, venue: nil)?.weather?.symbolName == "moon.stars.fill")
        #expect(viewModel.weatherLine(sport: .running, venue: .indoor(.treadmill)) == nil)
    }

    @Test("a failing weather backfill is swallowed")
    func backfillFailure() async {
        struct Failure: Error {}
        var ran = false
        await WeatherBackfill.run {
            ran = true
            throw Failure()
        }
        #expect(ran)
    }

    @Test("no line without weather")
    func none() {
        #expect(ActivityWeatherLine(nil) == nil)
        #expect(ActivityWeatherLine(Weather()) == nil)
    }
}
