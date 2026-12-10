import Foundation
import TrainingCore

/// Whether it was dark when an activity started, so its weather shows a moon rather than a sun (IOS-137).
enum Daylight {
    /// By the sun's height where the activity took place; without a route, by the clock: night from 19:00 to 7:00.
    static func isNight(at date: Date, bounds: GeographicBounds?, timeZone: TimeZone) -> Bool {
        guard let bounds else {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let hour = calendar.component(.hour, from: date)
            return hour < 7 || hour >= 19
        }
        let altitude = sunAltitude(
            at: date, latitude: (bounds.minLatitude + bounds.maxLatitude) / 2,
            longitude: (bounds.minLongitude + bounds.maxLongitude) / 2
        )
        // Below this the sun has set: its radius and the bending of light near the horizon.
        return altitude < -0.833
    }

    /// The sun's height above the horizon in degrees, from the low-precision formulas of the Astronomical Almanac,
    /// which are good to a fraction of a degree.
    static func sunAltitude(at date: Date, latitude: Double, longitude: Double) -> Double {
        let radians = Double.pi / 180
        let days = date.timeIntervalSince1970 / 86_400 - 10_957.5  // since 2000-01-01 12:00 UTC
        let anomaly = (357.528 + 0.985_600_3 * days) * radians
        let eclipticLongitude = (280.460 + 0.985_647_4 * days + 1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * radians
        let obliquity = (23.439 - 0.000_000_4 * days) * radians
        let declination = asin(sin(obliquity) * sin(eclipticLongitude))
        let rightAscension = atan2(cos(obliquity) * sin(eclipticLongitude), cos(eclipticLongitude))
        let siderealDegrees = (18.697_374_558 + 24.065_709_824_419_08 * days) * 15
        let hourAngle = (siderealDegrees + longitude) * radians - rightAscension
        let latitude = latitude * radians
        return asin(sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(hourAngle)) / radians
    }
}
