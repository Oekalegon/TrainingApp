import Foundation
import GeoCore
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("A planned workout's weather forecast (IOS-169)")
struct PlannedForecastTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }()
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 10))! }

    private func day(_ offset: Int, hour: Int = 9) -> Date {
        calendar.date(byAdding: DateComponents(day: offset, hour: hour - 10), to: now)!
    }

    private func plan(_ offset: Int, course: UUID? = nil) -> PlannedActivity {
        PlannedActivity(workoutID: UUID(), date: day(offset), courseID: course)
    }

    private func activity(_ offset: Int, venue: Venue? = nil, route: Bool = true) -> Activity {
        var activity = Activity(source: .manual, sport: .running, start: day(offset, hour: 8), duration: 1800)
        activity.venue = venue
        if route { activity.geographicBounds = GeographicBounds(minLatitude: 52, maxLatitude: 52.1, minLongitude: 5, maxLongitude: 5.1) }
        return activity
    }

    private func place(
        _ plan: PlannedActivity, venue: Venue? = nil, course: UUID? = nil, plans: [PlannedActivity] = [], activities: [Activity] = []
    ) -> ForecastPlace? {
        ForecastPlace.place(for: plan, venue: venue, courseID: course, plans: plans, activities: activities, now: now, calendar: calendar)
    }

    @Test("the plan's own course comes first")
    func ownCourse() {
        let course = UUID()
        #expect(place(plan(2), course: course, activities: [activity(-1)]) == .course(course))
    }

    @Test("a workout is outdoors unless set indoors; an indoor one gets no forecast")
    func indoorsOnlyWhenSet() {
        let course = UUID()
        #expect(place(plan(1), venue: nil, course: course) == .course(course))
        #expect(place(plan(1), venue: .outdoor(nil), course: course) == .course(course))
        #expect(place(plan(1), venue: .indoor(.treadmill), course: course) == nil)
        #expect(place(plan(1), venue: .indoor(nil), course: course) == nil)
    }

    @Test("only from today to the ten days the forecast reaches")
    func withinReach() {
        let course = UUID()
        #expect(place(plan(-1), course: course) == nil)
        #expect(place(plan(0), course: course) == .course(course))
        #expect(place(plan(9), course: course) == .course(course))
        #expect(place(plan(10), course: course) == nil)
    }

    @Test("without a course: the last outdoor activity with a route, or the last planned workout with a course, whichever came last")
    func lastPlace() {
        let older = UUID(), newer = UUID()
        let recentRun = activity(-2)
        let plans = [plan(-5, course: older), plan(-1, course: newer), plan(3, course: UUID())]
        // The planned workout a day ago is later than the run two days ago.
        #expect(place(plan(2), plans: plans, activities: [recentRun]) == .course(newer))
        // A run yesterday morning is later than a plan the day before.
        #expect(place(plan(2), plans: [plan(-2, course: older)], activities: [activity(-1)]).map { if case .activity = $0 { true } else { false } } == true)
        #expect(place(plan(2), plans: [], activities: [recentRun]) == .activity(recentRun.id))
        #expect(place(plan(2), plans: [plan(-3, course: older)]) == .course(older))
        #expect(place(plan(2)) == nil)
    }

    @Test("a treadmill run, a run without a route and a plan without a course don't count as the last place")
    func ignoredPlaces() {
        let outdoor = activity(-4)
        let activities = [outdoor, activity(-1, venue: .indoor(.treadmill)), activity(-1, route: false)]
        #expect(place(plan(2), plans: [plan(-1)], activities: activities) == .activity(outdoor.id))
    }

    @Test("the place sent is rounded to about a kilometre")
    func rounded() {
        let place = Coordinate(latitude: 52.093_812, longitude: 5.118_449).roundedForForecast
        #expect(place == Coordinate(latitude: 52.09, longitude: 5.12))
    }

    @Test("a forecast is kept for an hour for the same place and day; a failure isn't kept")
    @MainActor
    func keptForAnHour() async {
        let source = CountingSource()
        let forecasts = PlannedForecasts(source: source)
        let id = UUID()
        let place = Coordinate(latitude: 52.0931, longitude: 5.1184)
        let day = DateInterval(start: day(1, hour: 0), duration: 86_400)

        #expect(await forecasts.forecast(planID: id, at: place, day: day, now: now) != nil)
        // Rounded to the same place: still the kept one.
        _ = await forecasts.forecast(planID: id, at: Coordinate(latitude: 52.0929, longitude: 5.1201), day: day, now: now.addingTimeInterval(3000))
        #expect(await source.calls == 1)
        _ = await forecasts.forecast(planID: id, at: place, day: day, now: now.addingTimeInterval(3601))
        #expect(await source.calls == 2)
        // Another place asks again.
        _ = await forecasts.forecast(planID: id, at: Coordinate(latitude: 51, longitude: 4), day: day, now: now.addingTimeInterval(3700))
        #expect(await source.calls == 3)
        #expect(await source.places.allSatisfy { $0 == $0.roundedForForecast })

        await source.fail()
        let other = UUID()
        #expect(await forecasts.forecast(planID: other, at: place, day: day, now: now) == nil)
        await source.recover()
        #expect(await forecasts.forecast(planID: other, at: place, day: day, now: now) != nil)
    }

    @Test("the forecast's weather line: high and low, humidity, wind from its compass point, and 'Forecast' under it")
    func line() {
        let british = Locale(identifier: "en_GB")
        let line = ActivityWeatherLine(
            forecast: DayForecast(condition: .showers, highCelsius: 11.4, lowCelsius: 4.6, humidity: 0.82,
                                  windKilometersPerHour: 23, windDirectionDegrees: 250),
            locale: british)
        #expect(line.weather?.value == "11° / 5°")
        #expect(line.weather?.symbolName == "cloud.heavyrain.fill")
        #expect(line.weather?.accessibilityLabel == "Forecast: Showers, high 11 degrees Celsius, low 5 degrees Celsius")
        #expect(line.humidity?.value == "82%")
        #expect(line.wind?.value == "4 Bft")
        // Blowing from the west-southwest towards the east-northeast.
        #expect(line.wind?.symbolRotation == 70)
        #expect(line.wind?.symbolName == "location.north.fill")
        #expect(line.wind?.accessibilityLabel == "Wind: force 4, moderate breeze, from the west")
        #expect(line.caption == "Forecast")
        // The wind in the locale's own unit.
        let dutch = ActivityWeatherLine(forecast: DayForecast(highCelsius: 8, lowCelsius: 3, windKilometersPerHour: 23), locale: Locale(identifier: "nl_NL"))
        #expect(dutch.wind?.value == "4 Bft")
        let american = ActivityWeatherLine(forecast: DayForecast(highCelsius: 20, lowCelsius: 10, windKilometersPerHour: 16.1), locale: Locale(identifier: "en_US"))
        #expect(american.weather?.value == "68° / 50°")
        #expect(dutch.wind?.symbolName == "wind")
        #expect(dutch.weather?.symbolName == "thermometer.medium")
        #expect(ActivityWeatherLine(Weather(temperatureCelsius: 10), locale: british)?.caption == nil)
    }

    @Test("the Beaufort scale, from calm to hurricane")
    func beaufort() {
        #expect([0, 1.9, 2, 11.9, 12, 28.9, 29, 61.9, 62, 117.9, 118, 200].map { ActivityWeatherLine.beaufort(kilometersPerHour: $0).number }
                == [0, 0, 1, 2, 3, 4, 5, 7, 8, 11, 12, 12])
        #expect(ActivityWeatherLine.beaufort(kilometersPerHour: 25).name == "moderate breeze")
    }

    @Test("the eight compass points, the wind's direction rounded to the nearest")
    func compass() {
        #expect([0, 44, 46, 90, 180, 225, 292, 338, 359, 360, -10].map { ActivityWeatherLine.compassPoint($0).short }
                == ["N", "NE", "NE", "E", "S", "SW", "W", "N", "N", "N", "N"])
    }
}

/// A forecast source that counts its calls and can be made to fail.
private actor CountingSource: WeatherForecasting {
    private(set) var calls = 0
    private(set) var places: [Coordinate] = []
    private var failing = false

    func fail() { failing = true }
    func recover() { failing = false }

    func dayForecast(at place: Coordinate, day: DateInterval) async throws -> DayForecast? {
        calls += 1
        places.append(place)
        if failing { throw URLError(.notConnectedToInternet) }
        return DayForecast(condition: .clear, highCelsius: 10, lowCelsius: 2)
    }

    func attribution() async throws -> WeatherAttribution {
        WeatherAttribution(lightMarkURL: URL(string: "https://example.com/l")!, darkMarkURL: URL(string: "https://example.com/d")!,
                           legalPageURL: URL(string: "https://example.com/legal")!)
    }
}
