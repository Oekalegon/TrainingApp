import Foundation
import GeoCore
import OSLog
import TrainingCore

/// Where the planned workouts' forecasts log why one isn't shown (IOS-177): no place, no start, or what WeatherKit said.
/// In Xcode's console, or Console.app with the device attached, under the "Forecast" category.
let forecastLogger = Logger(subsystem: "TrainingApp", category: "Forecast")

/// The app's weather conditions (those Apple Health records), named apart from WeatherKit's, which share the name.
typealias RecordedWeatherCondition = WeatherCondition

/// A day's weather forecast for a planned workout (IOS-169, `docs/design/planned-workout-view.md`): a plan has a day and
/// no time, so the day's condition, high and low, humidity and wind.
struct DayForecast: Equatable, Sendable {
    var condition: WeatherCondition?
    var highCelsius: Double
    var lowCelsius: Double
    /// From 0 to 1.
    var humidity: Double?
    var windKilometersPerHour: Double?
    /// Where the wind comes from, in degrees clockwise from north.
    var windDirectionDegrees: Double?
}

/// What the Apple Weather data asks to be shown with it: its mark and the page that names its sources.
struct WeatherAttribution: Equatable, Sendable {
    /// The "Apple Weather" mark for a light background.
    let lightMarkURL: URL
    /// The "Apple Weather" mark for a dark background.
    let darkMarkURL: URL
    let legalPageURL: URL
}

/// Where the forecasts come from: WeatherKit in the app, a stand-in in tests and previews.
protocol WeatherForecasting: Sendable {
    /// The forecast for `day` at `place`; `nil` when the source has none for that day (too far ahead).
    func dayForecast(at place: Coordinate, day: DateInterval) async throws -> DayForecast?
    /// The attribution to show with a forecast.
    func attribution() async throws -> WeatherAttribution
}

/// Where a planned workout's forecast is asked for (IOS-169).
enum ForecastPlace: Equatable, Sendable {
    /// The start of a course: the plan's own, or that of the last planned workout before today with one.
    case course(UUID)
    /// Where the athlete's last outdoor activity started.
    case activity(UUID)

    /// How far ahead the forecast reaches, counting today: about ten days.
    static let daysAhead = 10

    /// The place for a plan's forecast, or `nil` when it gets none: an indoor workout, a day before today or past the
    /// forecast's reach, or no place to ask about.
    ///
    /// The plan's course first. Without one, the start of whichever came last before today: the athlete's last outdoor
    /// activity with a route, or the last planned workout with a course.
    ///
    /// - Parameters:
    ///   - plan: The planned workout.
    ///   - venue: Its workout's venue; a workout is outdoors unless set indoors (decided 2026-12-13).
    ///   - courseID: The plan's course (``TrainingModel/courseID(for:calendar:)``, which takes a race's course on its day).
    ///   - plans: Every plan, with its course, for the last one with a course.
    ///   - activities: The athlete's activities, for the last outdoor one.
    ///   - now: The moment the forecast is asked.
    ///   - calendar: The athlete's calendar, for the days.
    static func place(
        for plan: PlannedActivity, venue: Venue?, courseID: UUID?, plans: [PlannedActivity], activities: [Activity],
        now: Date, calendar: Calendar
    ) -> ForecastPlace? {
        if venue?.isIndoor == true {
            forecastLogger.info("No forecast for plan \(plan.id, privacy: .public): set indoors")
            return nil
        }
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: plan.date)
        guard day >= today, let last = calendar.date(byAdding: .day, value: daysAhead, to: today), day < last else {
            forecastLogger.info("No forecast for plan \(plan.id, privacy: .public): its day isn't today or within \(daysAhead) days")
            return nil
        }
        if let courseID { return .course(courseID) }

        let lastActivity = activities
            .filter { $0.start < now && $0.geographicBounds != nil && !($0.venue?.isIndoor ?? false) }
            .max { $0.start < $1.start }
        let lastCoursePlan = plans
            .filter { $0.courseID != nil && $0.date < today }
            .max { $0.date < $1.date }
        switch (lastActivity, lastCoursePlan) {
        case let (activity?, plan?):
            return plan.date > activity.start ? .course(plan.courseID!) : .activity(activity.id)
        case let (activity?, nil):
            return .activity(activity.id)
        case let (nil, plan?):
            return .course(plan.courseID!)
        case (nil, nil):
            forecastLogger.info("No forecast for plan \(plan.id, privacy: .public): no course, no earlier outdoor activity with a route, no earlier plan with a course")
            return nil
        }
    }
}

extension Coordinate {
    /// The coordinate rounded to a hundredth of a degree, about a kilometre: all a forecast needs, and all that is sent
    /// for one (decided 2026-12-13).
    var roundedForForecast: Coordinate {
        Coordinate(latitude: (latitude * 100).rounded() / 100, longitude: (longitude * 100).rounded() / 100)
    }
}

/// The forecasts of the planned workouts, kept so a plan's is asked at most once an hour (IOS-169). On the main actor,
/// as the screens that read it are.
@MainActor
final class PlannedForecasts {
    private struct Entry {
        let place: Coordinate
        let day: DateInterval
        let fetchedAt: Date
        let forecast: DayForecast?
    }

    private let source: any WeatherForecasting
    private var entries: [UUID: Entry] = [:]
    private var cachedAttribution: WeatherAttribution?
    /// How long a forecast is kept before it is asked again.
    static let lifetime: TimeInterval = 3600

    init(source: any WeatherForecasting) {
        self.source = source
    }

    /// The forecast of plan `planID` for `day` at `place`: the kept one when it is less than an hour old and for the same
    /// place and day, or else asked for. `nil` when the source has none or fails: nothing is shown then.
    func forecast(planID: UUID, at place: Coordinate, day: DateInterval, now: Date = .now) async -> DayForecast? {
        let place = place.roundedForForecast
        if let entry = entries[planID], entry.place == place, entry.day == day, now.timeIntervalSince(entry.fetchedAt) < Self.lifetime {
            return entry.forecast
        }
        // A failure isn't kept, so the screen asks again next time it opens.
        let forecast: DayForecast?
        do {
            forecast = try await source.dayForecast(at: place, day: day)
        } catch {
            forecastLogger.error("Forecast for plan \(planID, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        guard let forecast else {
            forecastLogger.info("The weather service has no forecast for plan \(planID, privacy: .public)'s day")
            return nil
        }
        forecastLogger.debug("Forecast for plan \(planID, privacy: .public) fetched")
        entries[planID] = Entry(place: place, day: day, fetchedAt: now, forecast: forecast)
        return forecast
    }

    /// The attribution, asked once.
    func attribution() async -> WeatherAttribution? {
        if let cachedAttribution { return cachedAttribution }
        do {
            cachedAttribution = try await source.attribution()
        } catch {
            forecastLogger.error("Weather attribution failed: \(String(describing: error), privacy: .public)")
        }
        return cachedAttribution
    }
}

extension PlannedWorkoutDetailViewModel {
    /// The athlete's calendar, in their time zone, for the forecast's days.
    private var forecastCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// Where the plan's forecast is asked for (``ForecastPlace/place(for:venue:courseID:plans:activities:now:calendar:)``),
    /// from the activities and plans the model has loaded; `nil` when it gets none.
    func forecastPlace(now: Date = .now) -> ForecastPlace? {
        ForecastPlace.place(
            for: plan, venue: summary.venue, courseID: courseID,
            // Each with the course it was run on, also one from its template (TRN-56).
            plans: model.plans.map { plan in
                var plan = plan
                plan.courseID = model.ownOrTemplateCourseID(for: plan)
                return plan
            },
            activities: model.activities,
            now: now, calendar: forecastCalendar)
    }

    /// The plan's day, in the athlete's time zone.
    var forecastDay: DateInterval {
        forecastCalendar.dateInterval(of: .day, for: plan.date) ?? DateInterval(start: plan.date, duration: 86_400)
    }
}
