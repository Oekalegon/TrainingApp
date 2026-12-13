#if canImport(WeatherKit)
import CoreLocation
import Foundation
import GeoCore
import TrainingCore
import WeatherKit

/// The planned workouts' forecasts from Apple's WeatherKit (IOS-169; decided 2026-12-13). Only the rounded place and
/// the day are sent (``Coordinate/roundedForForecast``). Needs the WeatherKit capability on the app's identifier.
struct WeatherKitForecaster: WeatherForecasting {
    func dayForecast(at place: Coordinate, day: DateInterval) async throws -> DayForecast? {
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        let days = try await WeatherService.shared.weather(for: location, including: .daily(startDate: day.start, endDate: day.end))
        // The service's days start at midnight where the place is, which needn't be the athlete's: the day whose middle is
        // nearest the plan's. None near it (more than half a day off) is no forecast for that day.
        let middle = day.start.addingTimeInterval(day.duration / 2)
        guard let weather = days.forecast.min(by: { abs($0.date.addingTimeInterval(43_200).timeIntervalSince(middle))
                < abs($1.date.addingTimeInterval(43_200).timeIntervalSince(middle)) }),
            abs(weather.date.addingTimeInterval(43_200).timeIntervalSince(middle)) <= 43_200
        else { return nil }
        // The day's high and low; the condition, humidity and wind of its daytime (7 to 19), when most runs are.
        let daytime = weather.daytimeForecast
        return DayForecast(
            condition: Self.condition(daytime.condition),
            highCelsius: weather.highTemperature.converted(to: .celsius).value,
            lowCelsius: weather.lowTemperature.converted(to: .celsius).value,
            humidity: (daytime.minimumHumidity + daytime.maximumHumidity) / 2,
            windKilometersPerHour: daytime.wind.speed.converted(to: .kilometersPerHour).value,
            windDirectionDegrees: daytime.wind.direction.converted(to: .degrees).value)
    }

    func attribution() async throws -> WeatherAttribution {
        let attribution = try await WeatherService.shared.attribution
        return WeatherAttribution(
            lightMarkURL: attribution.combinedMarkLightURL, darkMarkURL: attribution.combinedMarkDarkURL,
            legalPageURL: attribution.legalPageURL)
    }

    /// WeatherKit's condition as the conditions the activity's weather line draws (those Apple Health records).
    static func condition(_ condition: WeatherKit.WeatherCondition) -> RecordedWeatherCondition? {
        switch condition {
        case .clear, .hot: .clear
        case .mostlyClear: .fair
        case .partlyCloudy: .partlyCloudy
        case .mostlyCloudy: .mostlyCloudy
        case .cloudy: .cloudy
        case .foggy: .foggy
        case .haze: .haze
        case .smoky: .smoky
        case .blowingDust: .dust
        case .breezy, .windy: .windy
        case .drizzle: .drizzle
        case .sunShowers: .scatteredShowers
        case .rain, .heavyRain: .showers
        case .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms, .thunderstorms: .thunderstorms
        case .freezingDrizzle: .freezingDrizzle
        case .freezingRain: .freezingRain
        case .sleet: .sleet
        case .hail: .hail
        case .wintryMix: .mixedRainAndSnow
        case .flurries, .sunFlurries, .snow, .heavySnow, .blowingSnow, .blizzard, .frigid: .snow
        case .tropicalStorm: .tropicalStorm
        case .hurricane: .hurricane
        @unknown default: nil
        }
    }
}
#endif
