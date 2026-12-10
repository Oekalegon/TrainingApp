import Foundation
import os

/// Reads the weather of workouts imported before it was (IOS-137), after launch.
enum WeatherBackfill {
    private static let logger = Logger(subsystem: "TrainingApp", category: "Weather")

    /// Runs `backfill`. A failure is only logged: the activities then have no weather until a later launch.
    static func run(isolation: isolated (any Actor)? = #isolation, _ backfill: () async throws -> Int) async {
        do {
            let count = try await backfill()
            if count > 0 { logger.info("Read the weather of \(count, privacy: .public) activities") }
        } catch {
            logger.error("Weather backfill failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
