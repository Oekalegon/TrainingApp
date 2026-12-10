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
    }

    /// The temperature, or the condition's name when there is no temperature.
    let weather: Figure?
    let humidity: Figure?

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
