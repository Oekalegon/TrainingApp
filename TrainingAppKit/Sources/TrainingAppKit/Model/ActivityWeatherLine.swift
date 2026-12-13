import Foundation
import TrainingCore

/// The weather under the activity screen's title (IOS-137): two figures, the temperature with the condition's symbol and
/// the humidity, each with a small label under it. A figure without a value is left out, and without either there is
/// nothing to show, as for most indoor workouts.
struct ActivityWeatherLine: Equatable {
    struct Figure: Equatable {
        let symbolName: String
        let value: String
        let label: String
        /// The figure as VoiceOver reads it, with the condition the symbol stands for.
        let accessibilityLabel: String
        /// How far the symbol is turned clockwise, in degrees: the wind's arrow points where the wind blows.
        var symbolRotation: Double? = nil
    }

    /// The temperature, or the condition's name when there is no temperature.
    let weather: Figure?
    let humidity: Figure?
    /// The wind: only in a forecast (IOS-169), as Apple Health records none.
    var wind: Figure? = nil
    /// Under the figures in small type: "Forecast" for a planned workout's (IOS-169), `nil` for an activity's.
    var caption: String? = nil

    init?(_ weather: Weather?, isNight: Bool = false, locale: Locale = .autoupdatingCurrent) {
        guard let weather, !weather.isEmpty else { return nil }
        func temperature(_ width: Measurement<UnitTemperature>.FormatStyle.UnitWidth) -> String? {
            weather.temperatureCelsius.map {
                Measurement(value: $0, unit: UnitTemperature.celsius).formatted(.measurement(
                    width: width, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))
                ).locale(locale))
            }
        }
        let condition = weather.condition.map { Self.describe($0, isNight: isNight) }
        self.weather = (temperature(.abbreviated) ?? condition?.name).map { value in
            Figure(
                // Without a recorded condition nothing says it was cloudy, so only the time of day is shown.
                symbolName: condition?.symbolName ?? (isNight ? "moon.stars.fill" : "sun.max.fill"), value: value, label: "Weather",
                accessibilityLabel: "Weather: " + [condition?.name, temperature(.wide)].compactMap(\.self).joined(separator: ", ")
            )
        }
        humidity = weather.humidity.map {
            let value = $0.formatted(.percent.precision(.fractionLength(0)).locale(locale))
            return Figure(symbolName: "humidity.fill", value: value, label: "Humidity", accessibilityLabel: "Humidity: \(value)")
        }
    }

    /// A planned workout's forecast (IOS-169): the condition with the day's high and low, the humidity and the wind, and
    /// "Forecast" under them.
    init(forecast: DayForecast, locale: Locale = .autoupdatingCurrent) {
        func temperature(_ celsius: Double, _ width: Measurement<UnitTemperature>.FormatStyle.UnitWidth) -> String {
            Measurement(value: celsius, unit: UnitTemperature.celsius).formatted(.measurement(
                width: width, usage: .weather, numberFormatStyle: .number.precision(.fractionLength(0))
            ).locale(locale))
        }
        let condition = forecast.condition.map { Self.describe($0, isNight: false) }
        // Degrees alone ("9° / 3°"), in the locale's weather unit, so that the three figures fit side by side.
        let unit = UnitTemperature(forLocale: locale, usage: .weather)
        func degrees(_ celsius: Double) -> String {
            let value = Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: unit).value
            return value.formatted(.number.precision(.fractionLength(0)).locale(locale)) + "°"
        }
        let range = "\(degrees(forecast.highCelsius)) / \(degrees(forecast.lowCelsius))"
        weather = Figure(
            symbolName: condition?.symbolName ?? "thermometer.medium", value: range, label: "High / Low",
            accessibilityLabel: "Forecast: " + [condition?.name, "high \(temperature(forecast.highCelsius, .wide))",
                                                "low \(temperature(forecast.lowCelsius, .wide))"].compactMap(\.self).joined(separator: ", "))
        humidity = forecast.humidity.map {
            let value = $0.formatted(.percent.precision(.fractionLength(0)).locale(locale))
            return Figure(symbolName: "humidity.fill", value: value, label: "Humidity", accessibilityLabel: "Humidity: \(value)")
        }
        // In Beaufort (asked for 2026-12-13), as Dutch forecasts give it, with an arrow the way the wind blows.
        wind = forecast.windKilometersPerHour.map { speed in
            let force = Self.beaufort(kilometersPerHour: speed)
            let from = forecast.windDirectionDegrees.map(Self.compassPoint)
            return Figure(
                symbolName: forecast.windDirectionDegrees == nil ? "wind" : "location.north.fill", value: "\(force.number) Bft",
                label: "Wind",
                accessibilityLabel: "Wind: force \(force.number), \(force.name)" + (from.map { ", from the \($0.long)" } ?? ""),
                symbolRotation: forecast.windDirectionDegrees.map { ($0 + 180).truncatingRemainder(dividingBy: 360) })
        }
        caption = "Forecast"
    }

    /// The wind's force on the Beaufort scale, from 0 (calm) to 12 (hurricane), with its name. The upper bounds of
    /// forces 0 to 11, in kilometres an hour.
    static func beaufort(kilometersPerHour speed: Double) -> (number: Int, name: String) {
        let upperBounds: [Double] = [2, 6, 12, 20, 29, 39, 50, 62, 75, 89, 103, 118]
        let names = ["calm", "light air", "light breeze", "gentle breeze", "moderate breeze", "fresh breeze", "strong breeze",
                     "near gale", "gale", "strong gale", "storm", "violent storm", "hurricane"]
        let number = upperBounds.firstIndex { speed < $0 } ?? 12
        return (number, names[number])
    }

    /// The compass point the wind comes from, of eight, for VoiceOver.
    static func compassPoint(_ degrees: Double) -> (short: String, long: String) {
        let points = [("N", "north"), ("NE", "northeast"), ("E", "east"), ("SE", "southeast"),
                      ("S", "south"), ("SW", "southwest"), ("W", "west"), ("NW", "northwest")]
        let index = Int(((degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 45).rounded()) % 8
        return points[index]
    }

    /// Whether the weather says anything about the activity: only outdoors. Without a venue, running, cycling, walking
    /// and hiking are taken to be outdoors, and the rest, strength training among them, indoors.
    static func isShown(sport: Sport, venue: Venue?) -> Bool {
        if let venue { return !venue.isIndoor }
        return switch sport {
        case .running, .cycling, .walking, .hiking: true
        case .swimming, .strength, .coreStrengthTraining, .rowing, .other: false
        }
    }

    /// The condition's name and symbol; a sun in the symbol is a moon at night.
    private static func describe(_ condition: WeatherCondition, isNight: Bool) -> (name: String, symbolName: String) {
        switch condition {
        case .clear: ("Clear", isNight ? "moon.stars.fill" : "sun.max.fill")
        case .fair: ("Fair", isNight ? "moon.stars.fill" : "sun.max.fill")
        case .partlyCloudy: ("Partly cloudy", isNight ? "cloud.moon.fill" : "cloud.sun.fill")
        case .mostlyCloudy: ("Mostly cloudy", isNight ? "cloud.moon.fill" : "cloud.sun.fill")
        case .cloudy: ("Cloudy", "cloud.fill")
        case .foggy: ("Foggy", "cloud.fog.fill")
        case .haze: ("Haze", isNight ? "moon.haze.fill" : "sun.haze.fill")
        case .windy: ("Windy", "wind")
        case .blustery: ("Blustery", "wind")
        case .smoky: ("Smoky", "smoke.fill")
        case .dust: ("Dust", isNight ? "moon.dust.fill" : "sun.dust.fill")
        case .snow: ("Snow", "cloud.snow.fill")
        case .hail: ("Hail", "cloud.hail.fill")
        case .sleet: ("Sleet", "cloud.sleet.fill")
        case .freezingDrizzle: ("Freezing drizzle", "cloud.sleet.fill")
        case .freezingRain: ("Freezing rain", "cloud.sleet.fill")
        case .mixedRainAndHail: ("Rain and hail", "cloud.hail.fill")
        case .mixedRainAndSnow: ("Rain and snow", "cloud.sleet.fill")
        case .mixedRainAndSleet: ("Rain and sleet", "cloud.sleet.fill")
        case .mixedSnowAndSleet: ("Snow and sleet", "cloud.sleet.fill")
        case .drizzle: ("Drizzle", "cloud.drizzle.fill")
        case .scatteredShowers: ("Scattered showers", isNight ? "cloud.moon.rain.fill" : "cloud.sun.rain.fill")
        case .showers: ("Showers", "cloud.heavyrain.fill")
        case .thunderstorms: ("Thunderstorms", "cloud.bolt.rain.fill")
        case .tropicalStorm: ("Tropical storm", "tropicalstorm")
        case .hurricane: ("Hurricane", "hurricane")
        case .tornado: ("Tornado", "tornado")
        }
    }
}
